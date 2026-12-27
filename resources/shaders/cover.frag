// Rounded cover art in one pass: crops the image to fill the item (as
// Image.PreserveAspectCrop), zooms it about the centre and cuts the corners
// with an antialiased rounded rectangle. Replaces a layer + mask + MultiEffect
// per cover, so a grid of covers needs no offscreen buffers. It can also go
// into what is behind it along its left side, or down to its foot (melt).
// Rebuild cover.frag.qsb with resources/shaders/build.sh after changing it.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;   // the item, in pixels
    vec2 crop;   // the share of the image shown along x and y (<= 1)
    float radius;
    float zoom;
    vec4 square; // corners not rounded (1): top left, top right, bottom right, bottom left
    float eye;   // how far down the picture what matters is, when it is cut (0.5: its middle)
    float melt;  // the share of the width it takes to be all there, from the left; less than 0: of the height, from the foot
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = (qt_TexCoord0 - 0.5) * crop / zoom + 0.5;
    uv.y += (eye - 0.5) * (1.0 - crop.y);
    vec2 p = qt_TexCoord0 * size;
    vec2 pair = p.y < size.y * 0.5 ? square.xy : square.wz;
    float r = radius * (1.0 - (p.x < size.x * 0.5 ? pair.x : pair.y));
    vec2 q = abs(p - size * 0.5) - (size * 0.5 - vec2(r));
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float there = melt > 0.0 ? clamp(qt_TexCoord0.x / melt, 0.0, 1.0) : melt < 0.0 ? smoothstep(0.0, 1.0, (1.0 - qt_TexCoord0.y) / -melt) : 1.0;
    fragColor = texture(source, uv) * clamp(0.5 - d, 0.0, 1.0) * there * qt_Opacity;
}
