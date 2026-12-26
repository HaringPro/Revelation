#if !defined INCLUDE_LIB_WATER_WATER_FOG
#define INCLUDE_LIB_WATER_WATER_FOG

#include "/lib/water/Optics.glsl"

// Dual HG parameters are forward g, backward g and the backward fraction.
const vec3 waterPhaseLobes = vec3(0.87, -0.25, 0.11);

float WaterPhase(float mu) {
    return DualLobePhase(clampCos(mu), waterPhaseLobes.x, waterPhaseLobes.y, waterPhaseLobes.z);
}

// Mean light includes attenuation along both paths.
mat2x3 IntegrateWaterFog(FogMedium medium, vec3 meanLight, float rayLength) {
    return mat2x3(meanLight * (medium.scattering * rayLength), FogTransmittance(medium, rayLength));
}

// Use the series near zero optical depth, including cancellation along opposing paths.
vec3 MeanWaterTransmittance(vec3 opticalDepth, vec3 transmission) {
    vec3 integral = (1.0 - transmission) / maxEps(opticalDepth);
    vec3 series = 1.0 + opticalDepth * (opticalDepth * rcp(6.0) - 0.5);
    return mix(integral, series, lessThan(opticalDepth, vec3(0.02)));
}

vec3 MeanWaterTransmittance(vec3 opticalDepth) {
    return MeanWaterTransmittance(opticalDepth, exp(-opticalDepth));
}

//================================================================================================//

#ifdef DIMENSION_OVERWORLD
const vec3 waterSkyLobes = vec3(0.56, -0.2, 0.12);
const float waterG = mix(waterPhaseLobes.x, waterPhaseLobes.y, waterPhaseLobes.z);
const float waterSkyCos = 0.5 * (1.0 + sqrt(saturate(1.0 - 1.0 / (WATER_IOR * WATER_IOR))));

// h stores the two endpoint depths. k is extinction per unit vertical depth.
vec3 WaterPathTransmittance(vec3 viewTau, vec2 h, vec3 k) {
    vec3 endTau = viewTau + k * h.y;
    if (h.x < EPS) return MeanWaterTransmittance(endTau);
    vec3 startTau = k * h.x;
    return exp(-min(startTau, endTau)) * MeanWaterTransmittance(abs(endTau - startTau));
}

// Two-stream slab with no incoming light from below. Sky and sun share the
// diffuse return at the mean angle of Snell's window.
mat2x3 WaterDiffuseReturn(FogMedium medium, vec3 viewTau, vec2 h, out vec3 decay, out vec3 forward) {
    vec3 absorption = max0(medium.extinction - medium.scattering);
    vec3 exchange = 0.5 * (1.0 - waterG) * medium.scattering;
    decay = sqrt(absorption * (absorption + 2.0 * exchange));

    float depth = max(h.x, h.y);
    vec3 k = decay / waterSkyCos;
    forward = WaterPathTransmittance(viewTau, h, k);
    vec3 mirror = WaterPathTransmittance(viewTau, 2.0 * depth - h, k);
    vec3 span = depth * MeanWaterTransmittance(2.0 * k * depth);
    vec3 overlap = saturate(forward - mirror) / max(2.0 * k, vec3(FLT_MIN));

    // Use the limiting first moment when the two exponentials nearly coincide.
    float depthRange = abs(h.x - h.y);
    if (minOf(k) * depthRange < 0.01) {
        vec3 t = exp(-viewTau);
        vec3 meanT = MeanWaterTransmittance(viewTau, t);
        vec3 firstMoment = mix((meanT - t) / maxEps(viewTau), 0.5 + viewTau * (0.125 * viewTau - 1.0 / 3.0),
                               lessThan(viewTau, vec3(0.02)));
        vec3 remaining = (depth - h.x) * meanT + (h.x - h.y) * firstMoment;
        overlap = mix(overlap, remaining * exp(-k * depth), lessThan(k * depthRange, vec3(0.01)));
    }

    // Return downward loss and upward flux separately.
    vec3 coupling = max0(absorption + exchange - decay);
    vec3 norm = rcp(waterSkyCos + coupling * span);
    vec3 loss = coupling * max0(forward * span - overlap);
    return mat2x3(loss * norm, exchange * overlap * norm);
}

// Convolving HG lobes multiplies their anisotropies.
float WaterSecondPhase(float mu, vec3 incident) {
    vec2 gf = waterPhaseLobes.xy * incident.x;
    vec2 gb = waterPhaseLobes.xy * incident.y;
    return mix(DualLobePhase(mu, gf.x, gf.y, waterPhaseLobes.z),
               DualLobePhase(mu, gb.x, gb.y, waterPhaseLobes.z), incident.z);
}

// Remove single scattering before applying the diffuse return.
// Only the remaining directional flux follows the shadow visibility.
vec3 WaterMultipleScattering(vec3 excess, mat2x3 response, float phase, vec3 visibility, float skylight) {
    vec3 down = saturate(excess - response[0]);
    vec3 up = response[1];
    vec3 directional = saturate(down - up);
    vec3 diffuse = min(down, up) + up;
    return directional * phase * saturate(visibility) + diffuse * (uniformPhase * skylight);
}

//================================================================================================//

float WaterCloudVisibility(vec3 feetPlayerPos) {
    #if defined CLOUD_SHADOWS && defined VF_CLOUD_SHADOWS
        vec2 uv = FeetPlayerToCloudShadowScreenPos(feetPlayerPos).xy;
        if (saturate(uv) == uv) return textureLod(cloudShadowTex, uv, 0.0).x;
    #endif
    return 1.0 - wetness * 0.96;
}

#ifdef UW_VOLUMETRIC_FOG
vec3 WaterBeamVisibility(
    vec3 entry0, vec3 entry1, vec2 h, float rayLength,
    vec3 opticalSpan, float opacity, float skyVisibility, float dither
) {
    // Project refracted surface entries, then compare at the receiver depth.
    vec3 startClip = FeetPlayerToShadowClipPos(entry0);
    vec3 endClip = FeetPlayerToShadowClipPos(entry1);
    vec3 submerge = WorldToShadowClipDir(-shadowDirWorld) / max(shadowDirWorld.y, 0.05);
    startClip += submerge * h.x;
    endClip += submerge * h.y;

    // Sample the truncated exponential CDF of the least attenuated channel.
    vec3 channelSpan = abs(opticalSpan);
    float span = minOf(channelSpan);
    float invSpan = rcp(maxEps(span));
    float support = rayLength * saturate(4.6 * invSpan);
    #ifdef PASS_VOLUMETRIC_FOG
        float steps = min(float(UW_VF_MAX_SAMPLES), ceil(2.0 + support));
    #else
        float steps = min(float(UW_VF_MAX_SAMPLES), ceil(0.5 + support * 0.5));
    #endif
    float rSteps = rcp(steps);
    vec3 visibility = vec3(0.0);
    vec3 weightSum = vec3(0.0);

    #ifdef COLORED_VOLUMETRIC_FOG
        const bool sampleShadowColor = true;
    #else
        const bool sampleShadowColor = waterCausticsEnabled;
    #endif

    bool reverse = minOf(opticalSpan) < 0.0;
    float first = 0.0;

    for (uint i = 0u; i < uint(steps); ++i) {
        float u = (float(i) + min(dither, 0.9999)) * rSteps;
        float f = span < 0.001 ? u : saturate(-log(maxEps(1.0 - opacity * u)) * invSpan);

        // Relative RGB weights keep the first weight at one even in deep water.
        if (i == 0u) first = f;
        vec3 weight = exp((span - channelSpan) * (f - first));
        weightSum += weight;

        if (reverse) f = 1.0 - f;
        vec3 screenPos = ShadowClipToScreenPos(mix(startClip, endClip, f));
        // Unsigned bit order rejects negative coordinates and values >= 1 in one test.
        if (any(greaterThanEqual(floatBitsToUint(screenPos), uvec3(0x3F800000u)))) {
            visibility += weight * skyVisibility;
            continue;
        }

        float beam = textureLod(shadowtex1, screenPos, 0.0);
        if (sampleShadowColor) {
            ivec2 texel = ivec2(screenPos.xy * floor(realShadowMapRes));
            vec4 data = texelFetch(shadowcolor0, texel, 0);

            if (data.a == 1.0) beam *= skyVisibility;
            if (waterCausticsEnabled && IsWaterShadow(data.a)) {
                // First-order beam compression from the surface slope divergence.
                float depth = mix(h.x, h.y, f);
                float divergence = DecodeWaterShadow(data.rgb).z;
                beam *= 2.0 * saturate(0.5 - divergence * (2.0 * saturate(0.2 * depth)));
            }
            #ifdef COLORED_VOLUMETRIC_FOG
                bool tinted = !IsWaterShadow(data.a) && data.a < 1.0;
                if (tinted && texelFetch(shadowtex0, texel, 0).x < screenPos.z) {
                    visibility += weight * (beam * cube(data.rgb));
                    continue;
                }
            #endif
        }
        visibility += weight * beam;
    }
    return visibility / weightSum;
}
#endif // UW_VOLUMETRIC_FOG
#endif // DIMENSION_OVERWORLD

//================================================================================================//

// Prefer the local water level along the shadow ray. Use skylight loss under cover.
float EstimateWaterDepth(vec3 feetPlayerPos, inout float skylight) {
    #ifdef DIMENSION_OVERWORLD
        vec3 screenPos = ShadowClipToScreenPos(FeetPlayerToShadowClipPos(feetPlayerPos));
        if (saturate(screenPos) == screenPos) {
            ivec2 texel = ShadowUvToTexel(screenPos.xy);
            float mask = texelFetch(shadowcolor0, texel, 0).w;
            if (IsWaterShadow(mask)) {
                float depthDelta = texelFetch(shadowtex0, texel, 0).x - screenPos.z;
                float depth = WaterVerticalDepth(depthDelta);
                skylight = saturate(skylight + depth * rcp(15.0));
                return depth;
            }
        }
    #endif
    return (1.0 - skylight) * 15.0;
}

// Multiply mean incident light by scattering * length to obtain radiance.
vec3 MeanWaterLighting(
    FogMedium medium, vec3 startFeetPlayerPos, vec3 worldDir, float rayLength,
    float startDepth, float skylight, float dither, bool traceShadows
) {
    if (rayLength < EPS || maxOf(medium.scattering) < EPS) return vec3(0.0);
    #ifdef DIMENSION_NETHER
        return netherColorCustom * MeanWaterTransmittance(medium.extinction * rayLength);
    #else
        vec2 h = vec2(startDepth, max0(startDepth - worldDir.y * rayLength));
        vec3 viewTau = medium.extinction * rayLength;

        // Single scattering uses full extinction. Higher orders recover scattered light.
        vec3 decay, skyForward;
        mat2x3 response = WaterDiffuseReturn(medium, viewTau, h, decay, skyForward);
        vec3 skyBeam = WaterPathTransmittance(viewTau, h, medium.extinction / waterSkyCos);
        float skyPhase = DualLobePhase(worldDir.y, waterSkyLobes.x, waterSkyLobes.y, waterSkyLobes.z);
        float skyWindow = PI / waterSkyCos * (1.0 - WaterFresnel(0.67, WATER_IOR));
        float skyPhaseMS = WaterSecondPhase(worldDir.y, waterSkyLobes);
        vec3 skyMS = WaterMultipleScattering(skyForward - skyBeam, response, skyPhaseMS, vec3(skylight), skylight);
        vec3 source = global.skyUpIlluminance * skyWindow * (skyPhase * skylight * skyBeam + skyMS);

        // Preserve irradiance at the interface and evaluate the phase in water.
        vec3 lightDir = WaterLightDir();
        float mu = saturate(shadowDirWorld.y);
        if (mu < EPS || lightDir.y < EPS) return source;
        float invLightCos = rcp(lightDir.y);
        float transmission = (1.0 - WaterFresnel(mu, WATER_IOR)) * mu * invLightCos;
        float lightCos = dot(lightDir, worldDir);
        float phase = WaterPhase(lightCos);
        vec3 entry0 = startFeetPlayerPos + lightDir * (h.x * invLightCos);
        vec3 entry1 = startFeetPlayerPos + worldDir * rayLength + lightDir * (h.y * invLightCos);

        // Sample cloud visibility at the median optical depth.
        vec3 span = medium.extinction * (rayLength + (h.y - h.x) * invLightCos);
        vec3 survival = exp(-abs(span));
        float mid = abs(span.g) < 0.001 ? 0.5 : -log(0.5 + 0.5 * survival.g) / abs(span.g);
        float cloudVisibility = WaterCloudVisibility(mix(entry0, entry1, span.g < 0.0 ? 1.0 - mid : mid));

        vec3 visibility = vec3(skylight);
        #ifdef UW_VOLUMETRIC_FOG
            if (traceShadows) {
                visibility = WaterBeamVisibility(
                    entry0, entry1, h, rayLength, span, 1.0 - maxOf(survival), skylight, dither
                );
            }
        #endif

        vec3 lightWeight = MeanWaterTransmittance(abs(span), survival);
        if (h.x > 0.0) {
            float nearPath = min(h.x * invLightCos, rayLength + h.y * invLightCos);
            lightWeight *= FogTransmittance(medium, nearPath);
        }

        vec3 sunForward = WaterPathTransmittance(viewTau, h, decay * invLightCos);
        float sunPhaseMS = WaterSecondPhase(lightCos, waterPhaseLobes);
        vec3 sunMS = WaterMultipleScattering(sunForward - lightWeight, response, sunPhaseMS, visibility, skylight);
        source += global.directIlluminance * (transmission * cloudVisibility)
                * (phase * visibility * lightWeight + sunMS);
        return source;
    #endif
}

mat2x3 WaterSegmentFog(vec3 entry, vec3 dir, float rayLength, float startDepth, float skylight, float dither) {
    FogMedium medium = GetWaterMedium();
    vec3 light = MeanWaterLighting(medium, entry, dir, rayLength, startDepth, skylight, dither, true);
    return IntegrateWaterFog(medium, light, rayLength);
}

// Approximate off-screen visibility with skylight to avoid a second shadow march.
vec3 WaterReflectionRadiance(vec3 surface, vec3 dir, float skylight) {
    FogMedium medium = GetWaterMedium();
    vec3 light = MeanWaterLighting(medium, surface, dir, lodRenderDist, 0.0, skylight, 0.5, false);
    return light * (medium.scattering * lodRenderDist);
}

//================================================================================================//

#if defined PASS_VOLUMETRIC_FOG || (defined PASS_COMPOSITE && !defined UW_VOLUMETRIC_FOG)
#ifdef HANDHELD_LIGHTING
    #include "/lib/lighting/BRDF.glsl"
    #include "/lib/lighting/Handheld.glsl"

    // Handheld single scattering. The atan substitution concentrates samples near the lamp.
    vec3 WaterHandIntegral(FogMedium medium, vec3 viewDir, float rayLength) {
        if (HELD_LIGHT_BRIGHTNESS < EPS || max(heldBlockLightValue, heldBlockLightValue2) <= 0) return vec3(0.0);
        vec3 eye = firstPersonCamera ? vec3(0.0) : FeetPlayerToViewPos(-relativeEyePosition);
        vec3 sum = vec3(0.0);
        for (uint hand = 0u; hand < 2u; ++hand) {
            int level = hand == 0 ? heldBlockLightValue : heldBlockLightValue2;
            if (level <= 0) continue;
            vec4 emitter = HandheldEmitter(hand == 0 ? heldItemId : heldItemId2);
            vec3 pos = eye + HandheldOffset(hand == 0, emitter.a);
            float along = dot(pos, viewDir);
            float radialSq = max0(sdot(pos) - along * along);
            float range = float(level) + 2.0;
            float invRangeSq = rcp(sqr(range));
            float reach = range * sqrt(saturate(1.0 - radialSq * invRangeSq));
            vec2 interval = clamp(along + vec2(-reach, reach), 0.0, rayLength);
            if (interval.y <= interval.x) continue;

            float scale = sqrt(1.0 + radialSq);
            vec2 angles = atan((interval - along) / scale);
            vec3 integral = vec3(0.0);

            // Seven-point Gauss-Legendre rule on [0, 1].
            const vec2 rule[7] = vec2[7](
                vec2(0.02544604, 0.06474248), vec2(0.12923441, 0.13985270),
                vec2(0.29707742, 0.19091503), vec2(0.50000000, 0.20897959),
                vec2(0.70292258, 0.19091503), vec2(0.87076559, 0.13985270),
                vec2(0.97455396, 0.06474248)
            );
            for (uint i = 0u; i < 7u; ++i) {
                float u = scale * tan(mix(angles.x, angles.y, rule[i].x));
                float r2 = radialSq + u * u;
                float phase = WaterPhase(-u * inversesqrt(r2 + sqr(emitter.a)));
                vec3 attenuation = FogTransmittance(medium, along + u + sqrt(r2));
                integral += attenuation * (phase * sqr(1.0 - sqr(r2 * invRangeSq)) * rule[i].y);
            }
            sum += emitter.rgb * integral * (float(level) * (angles.y - angles.x) / scale);
        }
        return sum * (PI * HELD_LIGHT_BRIGHTNESS);
    }
#endif

vec3 CameraWaterLighting(FogMedium medium, vec3 worldDir, float rayLength, bool waterMask, float dither) {
    if (rayLength < EPS || maxOf(medium.scattering) < EPS) return vec3(0.0);
    vec3 eye = gbufferModelViewInverse[3].xyz;
    float skylight = eyeSkylightSmooth;
    bool exitsWater = waterMask && worldDir.y > 0.0;
    float startDepth = EstimateWaterDepth(eye, skylight);
    if (exitsWater) startDepth = rayLength * worldDir.y;
    vec3 light = MeanWaterLighting(medium, eye, worldDir, rayLength, startDepth, skylight, dither, true);
    #ifdef HANDHELD_LIGHTING
        light += WaterHandIntegral(medium, WorldToViewDir(worldDir), rayLength) / rayLength;
    #endif
    return light;
}
#endif

#endif // INCLUDE_LIB_WATER_WATER_FOG
