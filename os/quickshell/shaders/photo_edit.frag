#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float brightness;   // -1.0 .. 1.0
    float contrast;     // -1.0 .. 1.0
    float saturation;   // -1.0 .. 1.0
    float warmth;       // -1.0 .. 1.0
    float vignette;     // 0.0 .. 1.0
    float preset;       // 0=none, 1=vivid, 2=matte, 3=film, 4=mono, 5=warm, 6=cool
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 col = texture(source, qt_TexCoord0);
    vec3 rgb = col.rgb;

    // Brightness
    rgb += vec3(brightness * 0.45);

    // Contrast
    float c = 1.0 + contrast * 0.85;
    rgb = (rgb - 0.5) * c + 0.5;

    // Warmth
    rgb.r += warmth * 0.14;
    rgb.b -= warmth * 0.14;

    // Saturation
    float lum = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    rgb = mix(vec3(lum), rgb, 1.0 + saturation);

    // Presets
    if (preset > 0.5 && preset < 1.5) {
        // Vivid
        float l = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
        rgb = mix(vec3(l), rgb, 1.28);
        rgb = (rgb - 0.5) * 1.12 + 0.5;
    } else if (preset >= 1.5 && preset < 2.5) {
        // Matte
        rgb = rgb * 0.88 + 0.06;
        float l = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
        rgb = mix(vec3(l), rgb, 0.86);
    } else if (preset >= 2.5 && preset < 3.5) {
        // Film
        rgb.r *= 1.06;
        rgb.g *= 1.02;
        rgb.b *= 0.92;
        rgb = rgb * 0.94 + 0.03;
    } else if (preset >= 3.5 && preset < 4.5) {
        // B&W
        float l = dot(rgb, vec3(0.299, 0.587, 0.114));
        rgb = vec3((l - 0.5) * 1.18 + 0.5);
    } else if (preset >= 4.5 && preset < 5.5) {
        // Warm
        rgb.r += 0.08;
        rgb.b -= 0.07;
    } else if (preset >= 5.5) {
        // Cool
        rgb.r -= 0.06;
        rgb.b += 0.09;
    }

    // Vignette
    if (vignette > 0.001) {
        vec2 d = qt_TexCoord0 - vec2(0.5);
        float vig = smoothstep(0.32, 0.82, length(d));
        rgb *= (1.0 - vig * vignette * 0.78);
    }

    rgb = clamp(rgb, 0.0, 1.0);
    fragColor = vec4(rgb, col.a) * qt_Opacity;
}
