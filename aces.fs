#version 330

in vec2 fragTexCoord;
in vec4 fragColor;
out vec4 finalColor;

uniform sampler2D texture0;

vec3 ACESFilm(vec3 x) {
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    return clamp((x*(a*x+b))/(x*(c*x+d)+e), 0.0, 1.0);
}

void main() {
    vec4 texel = texture(texture0, fragTexCoord);
    
    // Strip negative EXR values to prevent NaN white-out
    vec3 color = max(texel.rgb, 0.0);
    
    color = ACESFilm(color);
    color = pow(color, vec3(1.0 / 2.2));
    
    // Apply Raylib's tint and preserve original alpha
    finalColor = vec4(color * fragColor.rgb, texel.a);
}