#include <metal_stdlib>
using namespace metal;

// Port of Mochy's Flagship AmbientBackdrop.kt. Each cell keeps its source cover color.
[[ stitchable ]] half4 mochyAmbient(float2 position, float4 bounds, float time,
                                    device const float *grid, int count) {
    float2 resolution = max(bounds.zw, float2(1.0));
    float2 uv = (position - bounds.xy) / resolution;
    float t = time * 6.2831853 / 100.0;
    float2 centered = uv - 0.5;
    centered.x *= resolution.x / resolution.y;
    float angle = 0.32 * sin(t) + 0.12 * sin(t * 3.0 + 1.1);
    float scale = 1.0 + 0.07 * sin(t * 2.0 + 0.6);
    float2 c = float2(centered.x * cos(angle) - centered.y * sin(angle),
                      centered.x * sin(angle) + centered.y * cos(angle)) / scale;
    c += 0.06 * float2(sin(c.y * 4.5 + t * 2.0), cos(c.x * 4.0 - t * 3.0));
    c += 0.035 * float2(sin((c.x + c.y) * 7.0 - t * 4.0), cos((c.x - c.y) * 6.0 + t * 5.0));
    float2 coordinates = (c + 0.5) * 4.0 - 0.5;
    float3 color = float3(0.0);
    float sum = 0.0001;
    for (int i = 0; i < min(count / 3, 16); i++) {
        float2 distance = coordinates - float2(i % 4, i / 4);
        float weight = exp(-dot(distance, distance) * 1.25);
        color += float3(grid[i * 3], grid[i * 3 + 1], grid[i * 3 + 2]) * weight;
        sum += weight;
    }
    color = (color / sum) * (1.0 - 0.16 * smoothstep(0.6, 1.0, uv.y));
    float grain = fract(sin(dot(position, float2(12.9898, 78.233))) * 43758.5453);
    return half4(half3(color + (grain - 0.5) / 255.0), 1.0);
}
