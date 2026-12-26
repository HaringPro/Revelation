/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

	Pass: Resolve refraction, media behind translucency, and camera fog

--------------------------------------------------------------------------------
*/

#define PASS_COMPOSITE

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 sceneOut;

//======// Uniform //=============================================================================//

uniform sampler2D shadowtex0;
uniform sampler2DShadow shadowtex1;
uniform sampler2D shadowcolor0;

#include "/lib/universal/Uniform.glsl"

//======// SSBO //================================================================================//

#include "/lib/universal/SSBO.glsl"

//======// Function //============================================================================//

#include "/lib/universal/Transform.glsl"
#include "/lib/universal/Fetch.glsl"
#include "/lib/universal/Random.glsl"

#include "/lib/atmosphere/Common.glsl"
#include "/lib/atmosphere/FogHistory.glsl"
#include "/lib/atmosphere/VanillaFog.glsl"

#include "/lib/lighting/shadow/Common.glsl"
#include "/lib/atmosphere/clouds/Common.glsl"
#if defined DIMENSION_NETHER
    #include "/lib/atmosphere/NetherFog.glsl"
#else
    #include "/lib/atmosphere/AtmosphericFog.glsl"
#endif

#include "/lib/water/WaterFog.glsl"
#include "/lib/lighting/SSRT.glsl"
#include "/lib/lighting/Refraction.glsl"

//================================================================================================//

vec3 ResolveTranslucency(ivec2 texelPos, vec3 viewPos, uvec2 materialPack) {
    uint materialID = materialPack.y;
    bool waterMask = materialID == MAT_WATER;
    bool particleMask = materialID == MAT_TRANSLUCENT_PARTICLE;

    vec3 worldNormal = FetchSurfaceNormal(texelPos);
    if (waterMask && dot(worldNormal, ViewToEyePlayerPos(viewPos)) > 0.0) worldNormal = -worldNormal;

    float skylight = Unpack2x8UY(materialPack.x);
    float dither = BlueNoise(texelPos, frameCounter + 4);
    vec3 scene = TransmittedRadiance(texelPos, viewPos, worldNormal, skylight, waterMask, particleMask, dither);
    vec4 lighting = texelFetch(colortex3, texelPos, 0);

    if (!waterMask) {
        vec4 tint = loadAlbedo(texelPos);
        vec3 albedo = sRGBToLinear(tint.rgb) * sRGB_2_Rec2020;
        if (particleMask) return min(mix(scene, albedo * lighting.rgb, tint.a), FP16_MAX);

        scene *= pow(albedo * oms(0.125 * tint.a), vec3(approxSqrt(tint.a + 0.25)));
        if (materialID == MAT_NETHER_PORTAL) {
            float emissive = EMISSIVE_BRIGHTNESS * 2.0 * maxOf(tint.rgb);
            scene += emissive * luminance(albedo) * albedo;
        }
    }
    return min(scene * lighting.a + lighting.rgb, FP16_MAX);
}

//================================================================================================//

// Approximate missing thin surfaces by rescaling a homogeneous fog segment.
mat2x3 MatchFogLength(mat2x3 fog, float ratio) {
    if (abs(ratio - 1.0) <= 0.05) return fog;
    vec3 transmission = pow(clamp(fog[1], EPS, 1.0), vec3(ratio));
    vec3 scale = (1.0 - transmission) / maxEps(1.0 - fog[1]);
    scale = mix(scale, vec3(ratio), greaterThan(fog[1], vec3(1.0 - EPS)));
    return mat2x3(fog[0] * scale, transmission);
}

// Keep the medium constant at each call so water only reconstructs the source.
mat2x3 ReconstructFog(ivec2 texelPos, float pathLength, bool water, uint waterTag) {
    ivec2 center = texelPos >> 1;
    ivec2 dir = (texelPos & 1) * 2 - 1;
    vec2 phase = 0.5 * saturate(0.5 - 0.5 * vec2(dir) * CURRENT_JITTER * scaledViewSize);
    uvec4 centerData = FetchFog(center, frameCounter);

    // Widen the kernel with noise without shifting its center away from the jittered pixel.
    float noise = saturate((FogHistoryStats(centerData).y - 0.09) * 5.0);
    float k = mix(0.005, 0.18, sqr(noise));
    vec3 kernelX = vec3(k, 1.0 - phase.x - 2.0 * k, phase.x + k);
    vec3 kernelY = vec3(k, 1.0 - phase.y - 2.0 * k, phase.y + k);

    const float depthScale = 18.0;
    float invPath = depthScale / maxEps(pathLength);
    mat2x3 sum = mat2x3(0.0);
    float sumWeight = 0.0;
    float sumPath = 0.0;

    for (uint i = 0u; i < 9u; ++i) {
        ivec2 offset = offset3x3[i];
        uvec4 data = i == 4u ? centerData : FetchFog(center + offset * dir, frameCounter);
        float tapLength = FogHistoryPath(data);
        float spatial = kernelX[1 + offset.x] * kernelY[1 + offset.y];
        float pathError = fma(tapLength, invPath, -depthScale);

        // Bound the exponent so even a 3x3 depth miss has a nonzero weight.
        float weight = spatial * exp2(-min(64.0, sqr(pathError)));
        // Current-frame water taps store the exit tag directly in Z.
        if (water && data.z != waterTag) weight = EPS;

        sum += UnpackFog(data) * weight;
        sumWeight += weight;
        sumPath += tapLength * weight;
    }

    sum *= rcp(sumWeight);
    if (water) return mat2x3(sum[0], vec3(1.0));
    return MatchFogLength(sum, pathLength / maxEps(sumPath / sumWeight));
}

//======// Main //================================================================================//
void main() {
    ivec2 texelPos = ivec2(gl_FragCoord.xy);
    SceneDepth depth = FetchSceneDepth(texelPos);
    vec3 viewPos = ScreenToViewPos(texelToUvScaled(texelPos), depth);

    uvec2 materialPack = loadMaterialPack(texelPos).xy;
    uint materialID = materialPack.y;
    bool translucent = materialID == MAT_WATER || materialID == MAT_GLASS
                    || materialID == MAT_NETHER_PORTAL || materialID == MAT_TRANSLUCENT_PARTICLE;
    vec3 sceneColor = translucent ? ResolveTranslucency(texelPos, viewPos, materialPack) : loadSceneMain(texelPos);

    float viewDistance = length(viewPos);
    float rayLength = FogPathLength(viewDistance);
    vec3 worldDir = ViewToEyePlayerPos(viewPos) / viewDistance;
    float fogMask = 1.0;

    if (isEyeInWater == 0) {
        #ifdef BORDER_FOG
            if (lessThanFLT1(depth.screenDepth)) {
                vec3 feetPlayerPos = ViewToFeetPlayerPos(viewPos);
                float density = exp2(-0.1 * max0(feetPlayerPos.y - 63.0))
                              * pow8(sdot(feetPlayerPos.xz) * rcp(sqr(lodRenderDist)));
                vec3 skyRadiance = AtmosphereSkyView(atmosphereCameraPos, worldDir, sunDirWorld);
                sceneColor = mix(skyRadiance, sceneColor, exp2(-BORDER_FOG_FALLOFF * density));
            }
        #endif

        #if defined DIMENSION_NETHER || defined VOLUMETRIC_FOG
            mat2x3 fog = ReconstructFog(texelPos, rayLength, false, 0u);
            sceneColor = ApplyFog(sceneColor, fog);
            fogMask = mean(fog[1]);
        #else
            float h = eyeAltitude - VF_HEIGHT;
            ExponentialHeightFog(
                global.directIlluminance * eyeSkylightSmooth, global.skyUpIlluminance * eyeSkylightSmooth,
                rayLength, h, h + rayLength * worldDir.y, dot(shadowDirWorld, worldDir), sceneColor
            );
        #endif
    } else if (isEyeInWater == 1) {
        FogMedium medium = GetWaterMedium();
        #ifdef UW_VOLUMETRIC_FOG
            uint waterTag = WaterFogTag(materialID == MAT_WATER, worldDir.y);
            vec3 source = ReconstructFog(texelPos, rayLength, true, waterTag)[0];
            vec3 transmission = FogTransmittance(medium, rayLength);
            vec3 albedo = medium.scattering / maxEps(medium.extinction);
            mat2x3 fog = mat2x3(source * albedo * (1.0 - transmission), transmission);
        #else
            vec3 light = CameraWaterLighting(medium, worldDir, rayLength, materialID == MAT_WATER, 0.5);
            mat2x3 fog = IntegrateWaterFog(medium, light, rayLength);
        #endif
        sceneColor = ApplyFog(sceneColor, fog);
        // Only scattering spreads light into bloom.
        fogMask = mean(exp(-medium.scattering * rayLength));
    }

    RenderVanillaFog(sceneColor, fogMask, viewDistance);

    #if DEBUG_NORMALS == 1
        sceneColor = FetchSurfaceNormal(texelPos) * 0.5 + 0.5;
    #elif DEBUG_NORMALS == 2
        sceneColor = FetchGeometryNormal(texelPos) * 0.5 + 0.5;
    #endif

    // TAA clips in YCoCg.
    #if defined TAA_ENABLED && RENDER_MODE == 1
        sceneColor = RGBToYCoCg(sceneColor);
    #endif

    sceneOut = vec4(sceneColor, saturate(1.0 - fogMask));
}
