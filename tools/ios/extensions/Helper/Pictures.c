// SPDX-License-Identifier: GPL-2.0-or-later
#include "Pictures.h"

#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <ImageIO/ImageIO.h>
#include <stdlib.h>

// A pixel of Java's: 0xAARRGGBB, the colour not multiplied with the alpha.
// The system draws with it multiplied.
static uint32_t multiplied(uint32_t pixel)
{
    const uint32_t a = pixel >> 24;
    if (a == 255) return pixel;
    if (a == 0) return 0;
    const uint32_t r = ((pixel >> 16 & 255) * a + 127) / 255, g = ((pixel >> 8 & 255) * a + 127) / 255, b = ((pixel & 255) * a + 127) / 255;
    return a << 24 | r << 16 | g << 8 | b;
}

static uint32_t divided(uint32_t pixel)
{
    const uint32_t a = pixel >> 24;
    if (a == 255 || a == 0) return a ? pixel : 0;
    uint32_t r = ((pixel >> 16 & 255) * 255 + a / 2) / a, g = ((pixel >> 8 & 255) * 255 + a / 2) / a, b = ((pixel & 255) * 255 + a / 2) / a;
    if (r > 255) r = 255;
    if (g > 255) g = 255;
    if (b > 255) b = 255;
    return a << 24 | r << 16 | g << 8 | b;
}

static CGColorSpaceRef colours(void)
{
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    return space;
}

static CGContextRef canvas(void *pixels, jint width, jint height)
{
    return CGBitmapContextCreate(pixels, (size_t)width, (size_t)height, 8, (size_t)width * 4, colours(), (uint32_t)kCGImageAlphaPremultipliedFirst | (uint32_t)kCGBitmapByteOrder32Little);
}

// The file as the system reads it; the caller lets go of both.
static CGImageSourceRef opened(JNIEnv *env, jbyteArray file, CFDataRef *data)
{
    const jsize size = (*env)->GetArrayLength(env, file);
    CFMutableDataRef bytes = CFDataCreateMutable(NULL, size);
    if (!bytes) return NULL;
    CFDataSetLength(bytes, size);
    (*env)->GetByteArrayRegion(env, file, 0, size, (jbyte *)CFDataGetMutableBytePtr(bytes));
    CGImageSourceRef source = CGImageSourceCreateWithData(bytes, NULL);
    if (!source) {
        CFRelease(bytes);
        return NULL;
    }
    *data = bytes;
    return source;
}

static jint number(CFDictionaryRef values, CFStringRef name)
{
    int result = 0;
    CFNumberRef value = values ? CFDictionaryGetValue(values, name) : NULL;
    if (value) CFNumberGetValue(value, kCFNumberIntType, &result);
    return result;
}

static jintArray pictureSize(JNIEnv *env, jclass type, jbyteArray file)
{
    (void)type;
    CFDataRef data;
    CGImageSourceRef source = opened(env, file, &data);
    if (!source) return NULL;
    CFDictionaryRef values = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    jint found[3] = {number(values, kCGImagePropertyPixelWidth), number(values, kCGImagePropertyPixelHeight), 0};
    static const struct { const char *name; jint kind; } kinds[] = {
        {"public.jpeg", 1}, {"public.png", 2}, {"org.webmproject.webp", 3}, {"com.compuserve.gif", 4}, {"public.avif", 5}, {"public.heic", 5}, {"public.heif", 5},
    };
    CFStringRef name = CGImageSourceGetType(source);
    for (size_t i = 0; name && i < sizeof kinds / sizeof *kinds; i++) {
        CFStringRef wanted = CFStringCreateWithCString(NULL, kinds[i].name, kCFStringEncodingUTF8);
        if (CFEqual(name, wanted)) found[2] = kinds[i].kind;
        CFRelease(wanted);
    }
    if (values) CFRelease(values);
    CFRelease(source);
    CFRelease(data);
    if (found[0] <= 0 || found[1] <= 0) return NULL;
    jintArray result = (*env)->NewIntArray(env, 3);
    if (result) (*env)->SetIntArrayRegion(env, result, 0, 3, found);
    return result;
}

static jboolean readPicture(JNIEnv *env, jclass type, jbyteArray file, jintArray pixels, jint width, jint height)
{
    (void)type;
    if (width <= 0 || height <= 0 || (*env)->GetArrayLength(env, pixels) < width * height) return JNI_FALSE;
    CFDataRef data;
    CGImageSourceRef source = opened(env, file, &data);
    if (!source) return JNI_FALSE;
    CGImageRef picture = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    jboolean done = JNI_FALSE;
    uint32_t *drawn = picture ? calloc((size_t)width * (size_t)height, 4) : NULL;
    CGContextRef context = drawn ? canvas(drawn, width, height) : NULL;
    if (context) {
        const int whole = CGImageGetWidth(picture) == (size_t)width && CGImageGetHeight(picture) == (size_t)height;
        CGContextSetInterpolationQuality(context, whole ? kCGInterpolationNone : kCGInterpolationHigh);
        CGContextSetBlendMode(context, kCGBlendModeCopy);
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), picture);
        CGContextRelease(context);
        for (size_t i = 0, count = (size_t)width * (size_t)height; i < count; i++) drawn[i] = divided(drawn[i]);
        (*env)->SetIntArrayRegion(env, pixels, 0, width * height, (const jint *)drawn);
        done = JNI_TRUE;
    }
    free(drawn);
    if (picture) CGImageRelease(picture);
    CFRelease(data);
    return done;
}

static jbyteArray writePicture(JNIEnv *env, jclass type, jintArray pixels, jint width, jint height, jboolean jpeg, jint quality)
{
    (void)type;
    if (width <= 0 || height <= 0 || (*env)->GetArrayLength(env, pixels) < width * height) return NULL;
    CFMutableDataRef raw = CFDataCreateMutable(NULL, 0), file = CFDataCreateMutable(NULL, 0);
    CFDataSetLength(raw, (CFIndex)width * height * 4);
    (*env)->GetIntArrayRegion(env, pixels, 0, width * height, (jint *)CFDataGetMutableBytePtr(raw));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(raw);
    // A JPEG has no alpha: what is see-through keeps its colour, black.
    const uint32_t layout = (uint32_t)(jpeg ? kCGImageAlphaNoneSkipFirst : kCGImageAlphaFirst) | (uint32_t)kCGBitmapByteOrder32Little;
    CGImageRef picture = CGImageCreate((size_t)width, (size_t)height, 8, 32, (size_t)width * 4, colours(), layout, provider, NULL, false, kCGRenderingIntentDefault);
    CGImageDestinationRef out = CGImageDestinationCreateWithData(file, jpeg ? CFSTR("public.jpeg") : CFSTR("public.png"), 1, NULL);
    jbyteArray result = NULL;
    if (picture && out) {
        const double share = quality / 100.0;
        CFNumberRef value = CFNumberCreate(NULL, kCFNumberDoubleType, &share);
        const void *names[] = {kCGImageDestinationLossyCompressionQuality}, *values[] = {value};
        CFDictionaryRef options = CFDictionaryCreate(NULL, names, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CGImageDestinationAddImage(out, picture, options);
        if (CGImageDestinationFinalize(out)) {
            const jsize size = (jsize)CFDataGetLength(file);
            result = (*env)->NewByteArray(env, size);
            if (result) (*env)->SetByteArrayRegion(env, result, 0, size, (const jbyte *)CFDataGetBytePtr(file));
        }
        CFRelease(options);
        CFRelease(value);
    }
    if (out) CFRelease(out);
    if (picture) CGImageRelease(picture);
    CGDataProviderRelease(provider);
    CFRelease(raw);
    CFRelease(file);
    return result;
}

// Letters the font lacks (Chinese, emoji, …) come from the system's others.
static CTFontRef font(JNIEnv *env, jstring family, jint style, jfloat size)
{
    const char *name = (*env)->GetStringUTFChars(env, family, NULL);
    const int bold = style & 1, italic = style & 2;
    CTFontRef made;
    if (name && name[0] == 'm') made = CTFontCreateWithName(CFSTR("Menlo"), size, NULL);
    else if (name && name[0] == 's' && name[1] == 'e') made = CTFontCreateWithName(CFSTR("Times New Roman"), size, NULL);
    else made = CTFontCreateUIFontForLanguage(bold ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem, size, NULL);
    if (name) (*env)->ReleaseStringUTFChars(env, family, name);
    const CTFontSymbolicTraits wanted = (bold ? kCTFontTraitBold : 0) | (italic ? kCTFontTraitItalic : 0);
    if (made && wanted) {
        CTFontRef styled = CTFontCreateCopyWithSymbolicTraits(made, size, NULL, wanted, kCTFontTraitBold | kCTFontTraitItalic);
        if (styled) {
            CFRelease(made);
            made = styled;
        }
    }
    return made;
}

// The text from `start` on, in `face`; painted when there is a colour, only
// its outline when that has a width.
static CFAttributedStringRef styled(JNIEnv *env, jstring text, jint start, CTFontRef face, CGColorRef colour, float outline)
{
    const jsize length = (*env)->GetStringLength(env, text) - start;
    if (length <= 0 || !face) return NULL;
    jchar *letters = malloc((size_t)length * sizeof *letters);
    if (!letters) return NULL;
    (*env)->GetStringRegion(env, text, start, length, letters);
    CFStringRef string = CFStringCreateWithCharacters(NULL, letters, length);
    free(letters);
    // In hundredths of the font's size.
    const float width = outline / (float)CTFontGetSize(face) * 100;
    CFNumberRef wide = CFNumberCreate(NULL, kCFNumberFloatType, &width);
    const void *names[] = {kCTFontAttributeName, kCTForegroundColorAttributeName, kCTStrokeColorAttributeName, kCTStrokeWidthAttributeName}, *values[] = {face, colour, colour, wide};
    CFDictionaryRef look = CFDictionaryCreate(NULL, names, values, !colour ? 1 : outline > 0 ? 4 : 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFAttributedStringRef result = CFAttributedStringCreate(NULL, string, look);
    CFRelease(look);
    CFRelease(wide);
    CFRelease(string);
    return result;
}

static jfloat textWidth(JNIEnv *env, jclass type, jstring text, jstring family, jint style, jfloat size)
{
    (void)type;
    CTFontRef face = font(env, family, style, size);
    CFAttributedStringRef string = styled(env, text, 0, face, NULL, 0);
    double width = 0;
    if (string) {
        CTLineRef line = CTLineCreateWithAttributedString(string);
        width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CFRelease(line);
        CFRelease(string);
    }
    if (face) CFRelease(face);
    return (jfloat)width;
}

static jint lineEnd(JNIEnv *env, jclass type, jstring text, jint start, jstring family, jint style, jfloat size, jfloat width)
{
    (void)type;
    const jsize length = (*env)->GetStringLength(env, text);
    if (start >= length) return length;
    CTFontRef face = font(env, family, style, size);
    CFAttributedStringRef string = styled(env, text, start, face, NULL, 0);
    CFIndex count = 0;
    if (string) {
        CTTypesetterRef setter = CTTypesetterCreateWithAttributedString(string);
        count = CTTypesetterSuggestLineBreak(setter, 0, width);
        // A line ends at the text's own line break, whatever the width.
        CFRange found;
        if (CFStringFindWithOptions(CFAttributedStringGetString(string), CFSTR("\n"), CFRangeMake(0, length - start), 0, &found) && found.location < count) count = found.location + 1;
        CFRelease(setter);
        CFRelease(string);
    }
    if (face) CFRelease(face);
    return start + (count > 0 ? (jint)count : 1);
}

static jfloatArray textMetrics(JNIEnv *env, jclass type, jstring family, jint style, jfloat size)
{
    (void)type;
    CTFontRef face = font(env, family, style, size);
    jfloat values[3] = {size, size / 4, 0};
    if (face) {
        values[0] = (jfloat)CTFontGetAscent(face);
        values[1] = (jfloat)CTFontGetDescent(face);
        values[2] = (jfloat)CTFontGetLeading(face);
        CFRelease(face);
    }
    jfloatArray result = (*env)->NewFloatArray(env, 3);
    if (result) (*env)->SetFloatArrayRegion(env, result, 0, 3, values);
    return result;
}

static void drawText(JNIEnv *env, jclass type, jintArray pixels, jint width, jint height, jstring text, jfloat x, jfloat y, jstring family, jint style, jfloat size, jint color, jfloat stroke, jfloatArray move)
{
    (void)type;
    if (width <= 0 || height <= 0 || (*env)->GetArrayLength(env, pixels) < width * height || (*env)->GetArrayLength(env, move) < 6) return;
    jfloat m[6];
    (*env)->GetFloatArrayRegion(env, move, 0, 6, m);
    const uint32_t argb = (uint32_t)color;
    const CGFloat parts[4] = {(argb >> 16 & 255) / 255.0, (argb >> 8 & 255) / 255.0, (argb & 255) / 255.0, (argb >> 24) / 255.0};
    CGColorRef colour = CGColorCreate(colours(), parts);
    CTFontRef face = font(env, family, style, size);
    CFAttributedStringRef string = styled(env, text, 0, face, colour, stroke);
    CTLineRef line = string ? CTLineCreateWithAttributedString(string) : NULL;
    uint32_t *drawn = line ? (*env)->GetPrimitiveArrayCritical(env, pixels, NULL) : NULL;
    if (drawn) {
        const size_t count = (size_t)width * (size_t)height;
        for (size_t i = 0; i < count; i++) drawn[i] = multiplied(drawn[i]);
        CGContextRef context = canvas(drawn, width, height);
        if (context) {
            // Java counts rows from the top, the system from the bottom.
            CGContextTranslateCTM(context, 0, height);
            CGContextScaleCTM(context, 1, -1);
            CGContextConcatCTM(context, CGAffineTransformMake(m[0], m[1], m[2], m[3], m[4], m[5]));
            CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
            CGContextSetLineJoin(context, kCGLineJoinRound);
            CGContextSetTextPosition(context, x, y);
            CTLineDraw(line, context);
            CGContextRelease(context);
        }
        for (size_t i = 0; i < count; i++) drawn[i] = divided(drawn[i]);
        (*env)->ReleasePrimitiveArrayCritical(env, pixels, drawn, 0);
    }
    if (line) CFRelease(line);
    if (string) CFRelease(string);
    if (face) CFRelease(face);
    CGColorRelease(colour);
}

int scancore_pictures_register(JNIEnv *env)
{
    static const JNINativeMethod methods[] = {
        {"pictureSize", "([B)[I", (void *)pictureSize},
        {"readPicture", "([B[III)Z", (void *)readPicture},
        {"writePicture", "([IIIZI)[B", (void *)writePicture},
        {"textWidth", "(Ljava/lang/String;Ljava/lang/String;IF)F", (void *)textWidth},
        {"lineEnd", "(Ljava/lang/String;ILjava/lang/String;IFF)I", (void *)lineEnd},
        {"textMetrics", "(Ljava/lang/String;IF)[F", (void *)textMetrics},
        {"drawText", "([IIILjava/lang/String;FFLjava/lang/String;IFIF[F)V", (void *)drawText},
    };
    jclass type = (*env)->FindClass(env, "com/mediumdev/scancore/host/ios/Native");
    if (type && (*env)->RegisterNatives(env, type, methods, sizeof methods / sizeof *methods) == JNI_OK) return 1;
    (*env)->ExceptionClear(env);
    return 0;
}

#ifdef SCANCORE_PICTURES_LIBRARY
// As a library of its own, for the check on a Mac (host/pictures.sh).
JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved)
{
    (void)reserved;
    JNIEnv *env;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_8) != JNI_OK || !scancore_pictures_register(env)) return JNI_ERR;
    return JNI_VERSION_1_8;
}
#endif
