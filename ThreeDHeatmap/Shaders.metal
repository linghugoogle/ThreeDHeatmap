//
//  Shaders.metal
//  ThreeDHeatmap
//
//  Created by linghugoogle on 2025/9/30.
//

#include <metal_stdlib>
using namespace metal;

struct Vertex {
    float3 position [[attribute(0)]];
    float4 color [[attribute(1)]];
    float3 normal [[attribute(2)]];
};

struct VertexOut {
    float4 position [[position]];
    float4 color;
    float3 worldPosition;
    float3 worldNormal;
    float3 eyePosition;
};

// 修改：文本顶点结构，使用纹理坐标
struct TextVertex {
    float3 position [[attribute(0)]];
    float2 texCoord [[attribute(1)]];
};

struct TextVertexOut {
    float4 position [[position]];
    float2 texCoord;
};

struct Uniforms {
    float4x4 modelViewProjectionMatrix;
    float4x4 modelMatrix;
    float4x4 normalMatrix;
    float3 cameraPosition;
};

vertex VertexOut vertex_main(const Vertex in [[stage_in]],
                            constant Uniforms& uniforms [[buffer(1)]]) {
    VertexOut out;
    
    float4 worldPosition = uniforms.modelMatrix * float4(in.position, 1.0);
    out.position = uniforms.modelViewProjectionMatrix * float4(in.position, 1.0);
    out.worldPosition = worldPosition.xyz;
    out.worldNormal = normalize((uniforms.normalMatrix * float4(in.normal, 0.0)).xyz);
    out.eyePosition = uniforms.cameraPosition;
    out.color = in.color;
    
    return out;
}

// 修改：文本顶点着色器，使用纹理坐标
vertex TextVertexOut text_vertex_main(const TextVertex in [[stage_in]],
                                     constant Uniforms& uniforms [[buffer(1)]]) {
    TextVertexOut out;
    out.position = uniforms.modelViewProjectionMatrix * float4(in.position, 1.0);
    out.texCoord = in.texCoord;
    return out;
}

fragment float4 fragment_main(VertexOut in [[stage_in]]) {
    float3 baseColor = in.color.rgb;
    
    // 多个光源设置
    float3 lightDir1 = normalize(float3(1.0, 1.0, 1.0));
    float3 lightDir2 = normalize(float3(-0.5, 1.0, -0.5));
    float3 lightDir3 = normalize(float3(0.0, -1.0, 0.5));
    
    float3 lightColor1 = float3(0.8, 0.8, 0.9);
    float3 lightColor2 = float3(0.4, 0.5, 0.6);
    float3 lightColor3 = float3(0.3, 0.3, 0.4);
    
    float3 normal = normalize(in.worldNormal);
    float3 viewDir = normalize(in.eyePosition - in.worldPosition);
    
    // 环境光
    float3 ambient = baseColor * 0.15;
    
    // 漫反射光照计算
    float diff1 = max(dot(normal, lightDir1), 0.0);
    float diff2 = max(dot(normal, lightDir2), 0.0);
    float diff3 = max(dot(normal, lightDir3), 0.0);
    
    float3 diffuse = baseColor * (diff1 * lightColor1 + diff2 * lightColor2 + diff3 * lightColor3);
    
    // 镜面反射
    float3 reflectDir1 = reflect(-lightDir1, normal);
    float3 reflectDir2 = reflect(-lightDir2, normal);
    
    float spec1 = pow(max(dot(viewDir, reflectDir1), 0.0), 32.0);
    float spec2 = pow(max(dot(viewDir, reflectDir2), 0.0), 16.0);
    
    float3 specular = (spec1 * lightColor1 + spec2 * lightColor2) * 0.3;
    
    // 边缘光效果
    float rim = 1.0 - max(dot(viewDir, normal), 0.0);
    rim = smoothstep(0.6, 1.0, rim);
    float3 rimColor = float3(0.2, 0.3, 0.4) * rim * 0.5;
    
    // 材质纹理效果
    float noise = fract(sin(dot(in.worldPosition.xz, float2(12.9898, 78.233))) * 43758.5453);
    float3 texture = float3(1.0 + noise * 0.1);
    
    float3 finalColor = (ambient + diffuse + specular + rimColor) * texture;
    
    return float4(finalColor, in.color.a);
}

// 修改：文本片段着色器，使用纹理采样
fragment float4 text_fragment_main(TextVertexOut in [[stage_in]],
                                  texture2d<float> textTexture [[texture(0)]],
                                  sampler textureSampler [[sampler(0)]]) {
    float4 textColor = textTexture.sample(textureSampler, in.texCoord);
    return textColor;
}
