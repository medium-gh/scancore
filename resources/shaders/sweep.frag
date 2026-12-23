// A soft, slanted light passing over a card that is loading, kept inside the
// card's round corners.
// Rebuild sweep.frag.qsb with resources/shaders/build.sh after changing it.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float across; // the card, in pixels
    float down;
    float radius;
    float wide;   // the light, in pixels
    float at;     // its middle
    vec4 light;
};

void main() {
    vec2 size = vec2(across, down);
    vec2 p = qt_TexCoord0 * size;
    // 18 degrees off upright.
    float along = (p.x - at) * 0.95105652 + (p.y - down * 0.5) * 0.30901699;
    float band = max(0.0, 1.0 - abs(along) / (wide * 0.5));
    vec2 q = abs(p - size * 0.5) - size * 0.5 + radius;
    float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    fragColor = light * band * clamp(0.5 - edge, 0.0, 1.0) * qt_Opacity;
}
