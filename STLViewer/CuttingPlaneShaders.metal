#include <metal_stdlib>

#if __has_include(<RealityKit/RealityKit.h>)
#include <RealityKit/RealityKit.h>
using namespace metal;
using namespace realitykit;

// Surface shader entry point must match the name used in Swift: "cuttingPlaneSurfaceShader"
[[visible]]
void cuttingPlaneSurfaceShader(realitykit::surface_parameters params)
{
    // This shader expects a custom value (x=planeCount, y=thickness)
    // and a custom texture containing plane equations and colors.
    // If you have authored a more complex implementation, keep it here.
    // For safety, if no custom texture is bound, do nothing.
    if (!params.custom_texture.is_bound()) {
        return;
    }

    float planeCount = params.custom_value.x;
    float thickness = params.custom_value.y;

    // Texture layout: row 0..N-1: plane equation (nx, ny, nz, d)
    // row width equals max planes; row 1..N-1 offset for colors
    texture2d<float> planesTex = params.custom_texture;
    sampler s(address::clamp_to_zero, filter::nearest);

    float3 pos = params.geometry().world_position().xyz;

    bool clipped = false;
    float3 accumColor = float3(0.0);

    for (int i = 0; i < (int)planeCount; ++i) {
        // Read plane equation from first row
        float4 eq = planesTex.read(uint2(i, 0));
        float dist = dot(eq.xyz, pos) + eq.w;
        if (abs(dist) < thickness) {
            float3 color = planesTex.read(uint2(i, 1)).xyz;
            accumColor = max(accumColor, color);
            clipped = true;
        }
    }

    if (clipped) {
        // Tint the surface where it intersects the plane(s)
        float3 base = params.base_color().rgb;
        base = max(base, accumColor);
        params.set_base_color(float4(base, params.base_color().a));
    }
}
#endif
