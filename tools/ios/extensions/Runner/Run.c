// SPDX-License-Identifier: GPL-2.0-or-later
#include "Run.h"
#include "Pages.h"
#include "Pictures.h"

#include <dlfcn.h>
#include <errno.h>
#include <jni.h>
#include <limits.h>
#include <mach/mach.h>
#include <os/proc.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

typedef jint (*CreateJava)(JavaVM **, void **, void *);

struct Line {
    struct Line *next;
    size_t length;
    char text[];
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
// All of these under the lock.
static struct Line *first, **last = &first;
static enum { Not, Starting, Running, Over } state = Not;
static char why[400];

// Set once, before Java's thread starts.
static ScancoreSaid said;
static void *saidTo;
static struct {
    char *library, *mainClass, **options, **arguments;
    int optionCount, argumentCount;
} given;

static void become(int now, const char *text)
{
    pthread_mutex_lock(&lock);
    state = now;
    if (text) strlcpy(why, text, sizeof why);
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
}

// Embedded.next: waits outside of Java, which may tidy up meanwhile.
static jbyteArray nextLine(JNIEnv *env, jclass type, jlong ms)
{
    (void)type;
    pthread_mutex_lock(&lock);
    if (state == Starting) {
        state = Running;
        pthread_cond_broadcast(&changed);
    }
    if (!first) {
        // (A day is as good as for ever here, and no number overflows.)
        const long wait = ms > 86400000 ? 86400000 : (long)ms;
        struct timeval now;
        gettimeofday(&now, NULL);
        const long micros = now.tv_usec + wait % 1000 * 1000;
        const struct timespec until = {now.tv_sec + wait / 1000 + micros / 1000000, micros % 1000000 * 1000};
        while (!first && pthread_cond_timedwait(&changed, &lock, &until) != ETIMEDOUT) {}
    }
    struct Line *line = first;
    if (line) {
        first = line->next;
        if (!first) last = &first;
    }
    pthread_mutex_unlock(&lock);
    if (!line) return NULL;
    jbyteArray bytes = (*env)->NewByteArray(env, (jsize)line->length);
    if (bytes) (*env)->SetByteArrayRegion(env, bytes, 0, (jsize)line->length, (const jbyte *)line->text);
    free(line);
    return bytes;
}

// Embedded.reply
static void replyLine(JNIEnv *env, jclass type, jbyteArray line)
{
    (void)type;
    const jsize length = (*env)->GetArrayLength(env, line);
    char *text = malloc((size_t)length + 1);
    if (!text) return;
    (*env)->GetByteArrayRegion(env, line, 0, length, (jbyte *)text);
    text[length] = 0;
    // Pages are this framework's own matter.
    if (!scancore_pages_take(text)) said(text, saidTo);
    free(text);
}

// What went wrong in Java, in one line.
static void thrown(JNIEnv *env, char *text, size_t size)
{
    jthrowable error = (*env)->ExceptionOccurred(env);
    if (!error) return;
    (*env)->ExceptionDescribe(env);
    (*env)->ExceptionClear(env);
    jclass type = (*env)->FindClass(env, "java/lang/Object");
    jstring words = (*env)->CallObjectMethod(env, error, (*env)->GetMethodID(env, type, "toString", "()Ljava/lang/String;"));
    (*env)->ExceptionClear(env);
    const char *chars = words ? (*env)->GetStringUTFChars(env, words, NULL) : NULL;
    if (!chars) return;
    strlcpy(text, chars, size);
    (*env)->ReleaseStringUTFChars(env, words, chars);
}

// The JavaScript engine and the database lie beside Java. Java is one library
// here with all of its own in it, and asked for another one it opens nothing
// (os::dll_load): it only looks through what is there already. So they are
// opened for it, to be seen by all. Just one of them may have a JNI_OnLoad,
// as Java would find the same one for both: the database has it.
static void openBeside(const char *name)
{
    const char *end = strstr(given.library, "/Java.framework/");
    char path[PATH_MAX];
    if (!end) return;
    snprintf(path, sizeof path, "%.*s/%s.framework/%s", (int)(end - given.library), given.library, name, name);
    if (!dlopen(path, RTLD_NOW | RTLD_GLOBAL)) fprintf(stderr, "%s\n", dlerror());
}

static void *run(void *nothing)
{
    (void)nothing;
    pthread_setname_np("Java");
    // Java looks its own functions up by name, so they must be visible to all.
    void *java = dlopen(given.library, RTLD_NOW | RTLD_GLOBAL);
    CreateJava create = java ? (CreateJava)dlsym(java, "JNI_CreateJavaVM") : NULL;
    if (!create) {
        become(Over, dlerror());
        return NULL;
    }
    openBeside("SQLite");
    openBeside("QuickJS");
    JavaVMOption *list = calloc((size_t)given.optionCount, sizeof *list);
    for (int i = 0; i < given.optionCount; i++) list[i].optionString = given.options[i];
    JavaVMInitArgs init = {.version = JNI_VERSION_1_8, .nOptions = given.optionCount, .options = list, .ignoreUnrecognized = JNI_FALSE};
    JavaVM *vm = NULL;
    JNIEnv *env = NULL;
    const jint status = create(&vm, (void **)&env, &init);
    free(list);
    char text[sizeof why];
    if (status != JNI_OK) {
        snprintf(text, sizeof text, "Java did not start (%d)", (int)status);
        become(Over, text);
        return NULL;
    }
    // A closed connection is an error to read, not a signal: Java without a
    // compiler ends the process on signals it does not expect.
    signal(SIGPIPE, SIG_IGN);
    scancore_pictures_register(env);

    strlcpy(text, "Java has no such class", sizeof text);
    jclass type = (*env)->FindClass(env, given.mainClass);
    if (type) {
        const JNINativeMethod methods[] = {{"next", "(J)[B", (void *)nextLine}, {"reply", "([B)V", (void *)replyLine}};
        // (Another class only in the checks, which needs neither.)
        if ((*env)->RegisterNatives(env, type, methods, 2) != JNI_OK) (*env)->ExceptionClear(env);
        jmethodID start = (*env)->GetStaticMethodID(env, type, "main", "([Ljava/lang/String;)V");
        if (start) {
            jobjectArray words = (*env)->NewObjectArray(env, given.argumentCount, (*env)->FindClass(env, "java/lang/String"), NULL);
            for (int i = 0; i < given.argumentCount; i++) (*env)->SetObjectArrayElement(env, words, i, (*env)->NewStringUTF(env, given.arguments[i]));
            (*env)->CallStaticVoidMethod(env, type, start, words);
            strlcpy(text, "It ended by itself", sizeof text);
        }
    }
    thrown(env, text, sizeof text);
    pthread_mutex_lock(&lock);
    const int was = state;
    pthread_mutex_unlock(&lock);
    become(Over, text);
    if (was == Running) said(NULL, saidTo);
    (*vm)->DetachCurrentThread(vm);
    return NULL;
}

static char **copied(const char *const *texts, int count)
{
    char **list = calloc((size_t)count + 1, sizeof *list);
    for (int i = 0; i < count; i++) list[i] = strdup(texts[i]);
    return list;
}

const char *scancore_java_start(const char *library, const char *mainClass, const char *const *options, int optionCount,
                                const char *const *arguments, int argumentCount, ScancoreSaid line, void *context)
{
    pthread_mutex_lock(&lock);
    if (state == Not) {
        state = Starting;
        said = line;
        saidTo = context;
        given.library = strdup(library);
        given.mainClass = strdup(mainClass);
        given.options = copied(options, optionCount);
        given.optionCount = optionCount;
        given.arguments = copied(arguments, argumentCount);
        given.argumentCount = argumentCount;
        // Room for Java, which takes this thread for its first.
        pthread_attr_t attributes;
        pthread_attr_init(&attributes);
        pthread_attr_setstacksize(&attributes, 16 << 20);
        pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
        pthread_attr_set_qos_class_np(&attributes, QOS_CLASS_USER_INITIATED, 0);
        pthread_t thread;
        if (pthread_create(&thread, &attributes, run, NULL) != 0) {
            state = Over;
            strlcpy(why, "There is no room for its thread", sizeof why);
        }
        pthread_attr_destroy(&attributes);
    }
    while (state == Starting) pthread_cond_wait(&changed, &lock);
    const char *text = state == Over ? why : NULL;
    pthread_mutex_unlock(&lock);
    return text;
}

void scancore_java_send(const char *line)
{
    const size_t length = strlen(line);
    struct Line *one = malloc(sizeof *one + length);
    if (!one) return;
    one->next = NULL;
    one->length = length;
    memcpy(one->text, line, length);
    pthread_mutex_lock(&lock);
    *last = one;
    last = &one->next;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&lock);
}

void scancore_java_memory(uint64_t *used, uint64_t *left)
{
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    *used = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) == KERN_SUCCESS ? info.phys_footprint : 0;
    *left = os_proc_available_memory();
}
