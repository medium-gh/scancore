// A speech bubble lifted off its page: what lies under the mask (red, with a
// soft edge), over its shadow (green).
// Rebuild lift.frag.qsb with resources/shaders/build.sh after changing it.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float shade; // the shadow's strength
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D mask;

void main() {
    vec4 cut = texture(mask, qt_TexCoord0);
    float body = smoothstep(0.35, 0.65, cut.r);
    vec4 paper = texture(source, qt_TexCoord0);
    fragColor = vec4(paper.rgb * body, max(body, cut.g * shade)) * qt_Opacity;
}
