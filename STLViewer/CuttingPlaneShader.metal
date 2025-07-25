//
//  CuttingPlaneShader.metal
//  STLViewer
//
//  Created by Russell Miller on 7/23/25.
//

#include <metal_stdlib>
using namespace metal;

struct CuttingPlaneUniforms {
    float3 planeNormal;
    float  planeDistance;
};

struct CuttingPlaneFragmentInput {
    float3 worldPosition [[user(worldPosition)]];
    float4 baseColor [[user(baseColor)]];
};

fragment float4 cuttingPlaneFragment(CuttingPlaneFragmentInput in [[stage_in]],
                                     constant CuttingPlaneUniforms& uniforms [[buffer(1)]])
{
    // Get world position of the current fragment
    float3 worldPosition = in.worldPosition;
    
    // Calculate signed distance from fragment to cutting plane
    float d = dot(worldPosition, normalize(uniforms.planeNormal)) - uniforms.planeDistance;
    
    // Discard fragments on the cut side
    if (d > 0.001) {  // Small epsilon for smoother edges
        discard_fragment();
    }
    
    // Optional: Add edge highlighting near the cut
    float4 baseColor = in.baseColor;
    if (abs(d) < 0.01) {
        // Highlight the cut edge slightly
        baseColor = mix(baseColor, float4(1.0, 1.0, 1.0, 1.0), 0.2);
    }
    
    return baseColor;
}
