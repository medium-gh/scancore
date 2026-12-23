// A ring that fills clockwise from its top, with round ends: how far along
// something is, round its button.
// Rebuild ring.frag.qsb with resources/shaders/build.sh after changing it.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float across; // in pixels
    float line;   // how thick, in pixels
    float share;  // 0 to 1
    vec4 track;
    vec4 lit;
};

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * across;
    float r = (across - line) * 0.5 - 0.5;
    float ring = abs(length(p) - r) - line * 0.5;
    float turn = atan(p.x, -p.y) / 6.28318530718;
    if (turn < 0.0) turn += 1.0;
    float end = share * 6.28318530718;
    float tips = min(length(p - vec2(0.0, -r)), length(p - vec2(sin(end), -cos(end)) * r)) - line * 0.5;
    float arc = share <= 0.0 ? 1.0 : share >= 1.0 || turn <= share ? ring : tips;
    float base = clamp(0.5 - ring, 0.0, 1.0);
    float on = clamp(0.5 - arc, 0.0, 1.0);
    fragColor = mix(track * base, lit, on) * qt_Opacity;
}
