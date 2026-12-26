#if !defined INCLUDE_LIB_LIGHTING_REFRACTION
#define INCLUDE_LIB_LIGHTING_REFRACTION

#include "/lib/water/Interface.glsl"

// Reconstruct each opaque hit with its own projection, including LOD geometry.
bool TraceRefraction(
    vec3 viewPos, vec3 rayDir, vec3 viewNormal, vec3 backViewPos,
    float dither, out vec2 hitUv, out vec3 hitViewPos
) {
    #ifdef RAYTRACED_REFRACTION
        vec3 screenPos;
        if (!ScreenSpaceRaytrace(viewPos, rayDir, dither, REFRACTION_SAMPLES, screenPos)) return false;
        hitUv = screenPos.xy;
        if (saturate(hitUv) != hitUv) return false;
        hitViewPos = ScreenToViewPos(hitUv, FetchOpaqueDepth(uvToTexelScaled(hitUv)));
        return hitViewPos.z < viewPos.z;
    #else
        // Newton's method for refraction, https://jcgt.org/published/0015/01/03/
        for (uint i = 0u; i < REFRACTION_SAMPLES; ++i) {
            float denom = dot(viewNormal, rayDir);
            if (abs(denom) < EPS) return false;
            float t = dot(backViewPos - viewPos, viewNormal) / denom;
            if (t <= 0.0) return false;
            hitViewPos = viewPos + rayDir * t;
            if (hitViewPos.z >= -near) return false;
            hitUv = ViewToScreenPos(hitViewPos).xy;
            if (saturate(hitUv) != hitUv) return false;
            ivec2 hitTexel = uvToTexelScaled(hitUv);
            backViewPos = ScreenToViewPos(hitUv, FetchOpaqueDepth(hitTexel));
            if (sdot(hitViewPos - backViewPos) < 0.25) {
                hitViewPos = backViewPos;
                return hitViewPos.z < viewPos.z;
            }
            viewNormal = WorldToViewDir(FetchGeometryNormal(hitTexel));
        }
        return false;
    #endif
}

//================================================================================================//

vec3 TransmittedRadiance(
    ivec2 texel, vec3 viewPos, vec3 worldNormal, float skylight,
    bool waterMask, bool particleMask, float dither
) {
    SceneDepth backDepth = FetchOpaqueDepth(texel);
    vec3 backViewPos = ScreenToViewPos(texelToUvScaled(texel), backDepth);
    vec3 scene = loadSceneMain(texel);
    ivec2 backTexel = texel;
    bool submerged = isEyeInWater == 1;

    if (!particleMask) {
        vec3 viewNormal = WorldToViewDir(worldNormal);
        float eta = waterMask ? (submerged ? WATER_IOR : 1.0 / WATER_IOR) : 1.0 / GLASS_IOR;
        vec3 rayDir = refract(normalize(viewPos), viewNormal, eta);
        if (sdot(rayDir) < EPS) return vec3(0.0); // Total internal reflection.

        #ifdef DIMENSION_OVERWORLD
            // Refract the sky direction without fitting a plane to the far clip.
            if (waterMask && submerged && !lessThanFLT1(backDepth.screenDepth)) {
                vec2 skyUv = rayDir.z < -EPS ? ViewToScreenPos(rayDir).xy : vec2(-1.0);
                if (minOf(skyUv) < 0.0 || maxOf(skyUv) >= 1.0) {
                    return textureBicubic(skyEnvMapTex, ProjectSkyMap(ViewToWorldDir(rayDir))).rgb;
                }
                ivec2 skyTexel = uvToTexelScaled(skyUv);
                SceneDepth skyDepth = FetchOpaqueDepth(skyTexel);
                if (!lessThanFLT1(skyDepth.screenDepth)) return loadSceneMain(skyTexel);
                backViewPos = ScreenToViewPos(skyUv, skyDepth);
                if (backViewPos.z >= viewPos.z) {
                    return textureBicubic(skyEnvMapTex, ProjectSkyMap(ViewToWorldDir(rayDir))).rgb;
                }
                scene = loadSceneMain(skyTexel);
            }
        #endif

        vec2 hitUv;
        vec3 hitViewPos;
        if (TraceRefraction(viewPos, rayDir, viewNormal, backViewPos, dither, hitUv, hitViewPos)) {
            float edge = smoothstep(0.8, 1.0, maxOf(abs(ScreenToNdcPos(hitUv, NO_JITTER))));
            backTexel = uvToTexelScaled(hitUv);
            scene = mix(loadSceneMain(backTexel), scene, edge);
            backViewPos = mix(hitViewPos, backViewPos, edge);
            if (edge > 0.5) backTexel = texel;
        } else if (waterMask && isEyeInWater == 0 && lessThanFLT1(backDepth.screenDepth)) {
            // On a miss, keep the background and estimate the path through a slab.
            vec3 normal = WorldToViewDir(FetchGeometryNormal(texel));
            float thickness = dot(viewPos - backViewPos, normal);
            float cosine = -dot(rayDir, normal);
            if (cosine > EPS && thickness > 0.0) backViewPos = viewPos + rayDir * min(thickness / cosine, lodRenderDist);
        }
    }

    if (isEyeInWater > 1) return scene;

    vec3 ray = ViewToWorldDir(backViewPos - viewPos);
    float rayLength = length(ray);
    if (rayLength <= EPS) return scene;

    vec3 dir = ray / rayLength;
    vec3 front = ViewToFeetPlayerPos(viewPos);

    // A direct surface hit starts at zero depth. Side walls still need the local water level.
    if (!submerged && waterMask && abs(worldNormal.y) >= 0.5) {
        return ApplyFog(scene, WaterSegmentFog(front, dir, rayLength, 0.0, skylight, dither));
    }

    // Glass or particles can hide a second interface. Composite from far to near.
    vec4 waterData = vec4(0.0);
    float backLength = rayLength;
    if (!waterMask) {
        waterData = texelFetch(colortex12, backTexel, 0);
        backLength *= WaterBackFraction(waterData, viewPos.z, backViewPos.z);
        if (backLength > EPS) skylight = waterData.z;
    }

    float waterLength = submerged ? rayLength - backLength : backLength;
    float airLength = submerged ? backLength : rayLength - backLength;

    mat2x3 waterFog = mat2x3(vec3(0.0), vec3(1.0));
    if (waterLength > EPS) {
        vec3 entry = submerged ? front : front + dir * airLength;
        float startDepth = 0.0;
        if (submerged || waterMask) startDepth = EstimateWaterDepth(entry, skylight);
        if (submerged && backLength > EPS && dir.y > 0.0) startDepth = waterLength * dir.y;

        waterFog = WaterSegmentFog(entry, dir, waterLength, startDepth, skylight, dither);
        if (!submerged) {
            scene = ApplyFog(scene, waterFog);
            if (waterMask) return scene;

            vec3 n = WaterInterfaceNormal(waterData);
            #ifdef DIMENSION_OVERWORLD
                vec3 sky = textureBicubic(skyEnvMapTex, ProjectSkyMap(reflect(dir, n))).rgb;
            #else
                vec3 sky = netherColorCustom;
            #endif
            float fresnel = WaterFresnel(abs(dot(n, dir)), WATER_IOR);
            scene = mix(scene / sqr(WATER_IOR), sky * smoothstep(0.3, 0.7, skylight), fresnel);
        }
    }

    if (airLength > EPS) {
        vec3 airStart = submerged ? front + dir * waterLength : front;
        vec3 airEnd = airStart + dir * min(airLength, lodRenderDist);
        #if defined DIMENSION_NETHER
            mat2x3 airFog = RaymarchNetherFog(airStart, airEnd, dither, 16);
            scene = ApplyFog(scene, airFog);
        #elif defined VOLUMETRIC_FOG
            mat2x3 airFog = RaymarchAtmosphericFog(airStart, airEnd, dither, VF_MAX_SAMPLES >> 1);
            scene = ApplyFog(scene, airFog);
        #else
            float startHeight = eyeAltitude + airStart.y - VF_HEIGHT;
            ExponentialHeightFog(global.directIlluminance * eyeSkylightSmooth,
                global.skyUpIlluminance * eyeSkylightSmooth, min(airLength, lodRenderDist),
                startHeight, startHeight + airEnd.y - airStart.y, dot(shadowDirWorld, dir), scene);
        #endif
    }

    if (submerged && waterLength > EPS) {
        if (backLength > EPS) {
            vec3 n = WaterInterfaceNormal(waterData);
            vec3 reflected = WaterReflectionRadiance(front + dir * waterLength, reflect(dir, n), skylight);
            float fresnel = WaterFresnel(abs(dot(n, dir)), 1.0 / WATER_IOR);
            scene = mix(scene * sqr(WATER_IOR), reflected, fresnel);
        }
        scene = ApplyFog(scene, waterFog);
    }
    return scene;
}

#endif // INCLUDE_LIB_LIGHTING_REFRACTION
