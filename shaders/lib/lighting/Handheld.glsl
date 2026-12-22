#if !defined INCLUDE_LIB_LIGHTING_HANDHELD
#define INCLUDE_LIB_LIGHTING_HANDHELD

uniform bool isRightHanded;
uniform bool firstPersonCamera;
uniform vec3 relativeEyePosition;
uniform vec3 playerBodyVector;

// item.properties assigns color within each 16-ID bank and emitter size by bank.
vec4 HandheldEmitter(int itemId) {
	// Preconverted from the indicated sRGB values to the working linear Rec.2020 space.
	const vec3 colors[10] = vec3[10](
		vec3(0.805575, 0.551119, 0.187721), // Flame (1.00, 0.75, 0.41)
		vec3(0.288143, 0.571685, 0.949911), // Soul flame (0.30, 0.80, 1.00)
		vec3(0.636837, 0.094165, 0.027735), // Redstone (1.00, 0.18, 0.10)
		vec3(0.705592, 0.966845, 0.893883), // Aquatic (0.76, 1.00, 0.95)
		vec3(0.900043, 0.796605, 0.360608), // Golden (1.00, 0.90, 0.59)
		vec3(0.429574, 0.183986, 0.917339), // Violet (0.76, 0.42, 1.00)
		vec3(0.613522, 0.953994, 0.522075), // Verdant (0.68, 1.00, 0.72)
		vec3(0.915297, 0.768106, 0.937596), // Pearlescent (1.00, 0.88, 0.98)
		vec3(0.693045, 0.249539, 0.055570), // Ember (1.00, 0.48, 0.17)
		vec3(0.403693, 0.931108, 0.543506)  // Copper flame (0.32, 1.00, 0.74)
	);
	const float radii[3] = float[3](0.055, 0.105, 0.18);
    uint profile = uint(itemId) - 20000u;
    uint colorId = (profile & 15u) - 1u;
    if (profile >= 48u || colorId >= 10u) return vec4(blocklightColor, 0.09);
    return vec4(colors[colorId], radii[profile >> 4u]);
}

// View-space offset from the player's eyes, including in third person.
vec3 HandheldOffset(bool mainHand, float radius) {
    float side = mainHand == isRightHanded ? 1.0 : -1.0;
    if (firstPersonCamera) {
        vec3 viewPos = vec3(side * 0.25, -0.2, -0.3);
        vec2 screenUv = ViewToScreenPos(viewPos).xy;
        if (minOf(screenUv) >= 0.0 && maxOf(screenUv) < 1.0) {
            float screenDepth = loadDepth2(uvToTexelScaled(screenUv));
            if (screenDepth < 1.0) viewPos *= saturate((ScreenDepthToViewZ(screenDepth) + radius) / viewPos.z);
        }
        return viewPos;
    }

    vec2 forward = playerBodyVector.xz;
    forward = sdot(forward) > EPS ? normalize(forward) : vec2(0.0, 1.0);
    vec2 offset = 0.18 * forward + side * 0.36 * vec2(-forward.y, forward.x);
    return WorldToViewDir(vec3(offset.x, -0.68, offset.y));
}

#ifdef HANDHELD_SHADOWS
float HandheldVisibility(ivec2 texelPos, vec3 viewPos, vec3 viewGeoNormal, vec3 lightViewDir, float reach, float dither) {
    reach = min(reach, 4.0);
    if (lightViewDir.z > EPS) reach = min(reach, (-near - viewPos.z) / lightViewDir.z);
    if (viewPos.z >= -near || reach < EPS) return 1.0;

    // Clip once in render pixels. Each tap lies strictly inside its interval.
    vec3 endViewPos = viewPos + lightViewDir * reach;
    vec2 startPixel = vec2(texelPos) + 0.5;
    vec2 pixelDelta = ViewToScreenPos(endViewPos).xy * scaledViewSize - startPixel;
    vec2 edgePixels = mix(startPixel, scaledViewSize - startPixel, greaterThan(pixelDelta, vec2(0.0)));
    float limit = saturate(minOf(edgePixels / maxEps(abs(pixelDelta))));

    // Reciprocal view depth is linear along the projected segment.
    vec2 invViewDepth = -1.0 / vec2(viewPos.z, endViewPos.z);
    vec2 normalStep = 2.0 * viewGeoNormal.xy * scaledTexelSize * diagonal2(gbufferProjectionInverse);
    float plane = dot(viewGeoNormal, viewPos);
    // Limit the depth slab near the emitter, retaining 0.1 blocks for grazing rays.
    float thickness = min(0.1, -0.02 * endViewPos.z / maxEps(abs(lightViewDir.z)));

    // A short segment gets six evenly spaced taps. Longer rays use two batches,
    // with denser sampling near the receiver and fixed endpoints across frames.
    const int batchSize = 6;
    bool shortRay = maxOf(abs(pixelDelta)) * limit <= float(batchSize);
    float first = 1.0;
    for (int i = 0; i < 2 * batchSize; ++i) {
        if (i == batchSize && (shortRay || first < 1.0)) break;
        vec2 u = vec2(i, i + 1) * rcp(2.0 * float(batchSize));
        u += (dither - 0.5) * u * (1.0 - u) * 0.22;
        vec2 interval = shortRay ? vec2(i, i + 1) * rcp(float(batchSize)) : sqr(u) * (1.5 - 0.5 * u);
        interval *= limit;
        float t = 0.5 * (interval.x + interval.y);
        ivec2 texel = ivec2(startPixel + pixelDelta * t);
        float screenDepth = loadDepth2(texel);
        float sceneInvViewDepth = ScreenDepthToInvViewDepth(screenDepth, gbufferProjection);

        // Signed height above the receiver plane divided by the sampled view depth.
        float height = dot(normalStep, vec2(texel - texelPos)) - plane * (sceneInvViewDepth - invViewDepth.x);
        vec2 rayInvViewDepth = invViewDepth.x + (invViewDepth.y - invViewDepth.x) * interval;
        bool hit = height > scaledTexelSize.y && sceneInvViewDepth > minOf(rayInvViewDepth)
                && sceneInvViewDepth * (1.0 - thickness * maxOf(rayInvViewDepth)) < maxOf(rayInvViewDepth);
        first = min(first, hit ? t : 1.0);
    }

    // Convert the nearest hit back to view-space travel for the 2 to 4 block fade.
    float travel = reach * first * invViewDepth.y / mix(invViewDepth.x, invViewDepth.y, first);
    return first == 1.0 ? 1.0 : smoothstep(2.0, 4.0, travel);
}
#endif

const uint HANDHELD_DIFFUSE = 1u;
const uint HANDHELD_SPECULAR = 2u;

// Positions, directions and normals are in view space.
void HandheldLighting(
    ivec2 texelPos, vec3 viewPos, vec3 viewGeoNormal, vec3 viewNormal, vec3 toEyeViewDir,
    vec3 albedo, float roughness, vec3 f0, float dither,
    uint lobes, inout vec3 diffuse, inout vec3 specular
) {
    if (HELD_LIGHT_BRIGHTNESS <= 0.0 || max(heldBlockLightValue, heldBlockLightValue2) <= 0) return;

    vec3 eyeViewPos = firstPersonCamera ? vec3(0.0) : FeetPlayerToViewPos(-relativeEyePosition);
    vec3 viewOffset = viewPos - eyeViewPos;
    float eyeDist2 = sdot(viewOffset);
    float NdotV = saturate(dot(viewNormal, toEyeViewDir));

    for (uint hand = 0u; hand < 2u; ++hand) {
        bool mainHand = hand == 0u;
        int level = mainHand ? heldBlockLightValue : heldBlockLightValue2;
        float range = float(level) + 2.0;
        // Both hand offsets are less than a block from the eyes.
        if (level <= 0 || eyeDist2 >= sqr(range + 1.0)) continue;

        vec4 emitter = HandheldEmitter(mainHand ? heldItemId : heldItemId2);
        vec3 toLight = HandheldOffset(mainHand, emitter.a) - viewOffset;
        float dist2 = sdot(toLight);
        if (dist2 >= sqr(range) || dist2 < EPS) continue;

        float invDist = inversesqrt(dist2);
        vec3 lightViewDir = toLight * invDist;
        float NdotL = saturate(dot(viewNormal, lightViewDir));
        if (NdotL < EPS) continue;

        #ifdef HANDHELD_SHADOWS
            float visibility = HandheldVisibility(texelPos, viewPos, viewGeoNormal, lightViewDir,
                dist2 * invDist - emitter.a, fract(dither + float(hand) * 0.5));
            if (visibility < EPS) continue;
        #else
            const float visibility = 1.0;
        #endif

        float rangeRatio2 = dist2 / sqr(range);
        float falloff = sqr(1.0 - sqr(rangeRatio2)) / (1.0 + dist2);
        vec3 radiance = emitter.rgb * (PI * HELD_LIGHT_BRIGHTNESS * float(level) * falloff * visibility * NdotL);

        // Guard opposing light and view directions on close surfaces.
        vec3 H = lightViewDir + toEyeViewDir;
        H *= inversesqrt(maxEps(sdot(H)));
        float NdotH = saturate(dot(viewNormal, H));
        float VdotH = saturate(dot(toEyeViewDir, H));
        if ((lobes & HANDHELD_DIFFUSE) != 0u) {
            diffuse += radiance * DiffuseHammon(NdotV, NdotL, VdotH, NdotH, roughness, albedo);
        }
        if ((lobes & HANDHELD_SPECULAR) != 0u) {
            // Sharp metal highlights can exceed the RGBA16F target.
            vec3 highlight = radiance * SpecularGGX(VdotH, NdotV, NdotL, NdotH, roughness, f0);
            specular = min(specular + highlight, vec3(FP16_MAX));
        }
    }
}

#endif // INCLUDE_LIB_LIGHTING_HANDHELD
