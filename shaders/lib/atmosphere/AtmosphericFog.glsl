#if !defined INCLUDE_LIB_ATMOSPHERE_ATMOSPHERIC_FOG
#define INCLUDE_LIB_ATMOSPHERE_ATMOSPHERIC_FOG

#include "/lib/atmosphere/Rainbow.glsl"
#include "/lib/atmosphere/clouds/Common.glsl"

uniform float biomeSandstorm;
uniform float biomeSnowstorm;
uniform float biomeGreenVapor;

//================================================================================================//

// x: Rayleigh y: Mie
const vec2 falloffScale = -1.0 / vec2(32.0, 12.0);

vec2 CalculateFogDensity(vec3 feetPlayerPos, float uniformFog) {
	vec3 worldPos = FeetPlayerToWorldPos(feetPlayerPos);

	vec2 density = saturate(exp2(abs(worldPos.y - VF_HEIGHT) * falloffScale));

#if VF_NOISE_QUALITY == LOW
	vec2 noisePos = worldPos.xz - weatherWindDir * worldTimeCounter;
	float noise = texture(noisetex, noisePos * 0.001).z;
#elif VF_NOISE_QUALITY == MEDIUM
	vec3 windOffset = vec3(weatherWindDir * 0.05, 0.03).xzy * worldTimeCounter;
	vec3 noisePos = worldPos * 0.03 - windOffset;
	float noise = Pseudo3DNoise(noisePos) * 2.5;
	noise -= Pseudo3DNoise(noisePos * 4.0 - windOffset);
#endif

	density.y *= sqr(noise) * (0.5 + biomeSandstorm * 2.0 + biomeSnowstorm);
	density += uniformFog * linearstep(512.0, 384.0, worldPos.y);

	return density;
}

//================================================================================================//

#if !defined CLOUD_SHADOWS || defined PASS_GEN_SKY_MAP
	#undef VF_CLOUD_SHADOWS
#endif

mat2x3 RaymarchAtmosphericFog(vec3 startFeetPlayerPos, vec3 endFeetPlayerPos, float dither, uint steps) {
	float rayLength = sdot(endFeetPlayerPos - startFeetPlayerPos);
	float norm = inversesqrt(rayLength);
	rayLength *= norm;

	vec3 worldDir = (endFeetPlayerPos - startFeetPlayerPos) * norm;

	float maxDist = lodRenderDist;
	rayLength = min(rayLength, maxDist);

    float stepCount = float(steps);
    float stepInverse = 1.0 / stepCount;

	#if defined PASS_VOLUMETRIC_FOG
		vec3 shadowClipStart = FeetPlayerToShadowClipPos(startFeetPlayerPos);
		vec3 shadowClipDir = WorldToShadowClipDir(worldDir);
	#endif

	float LdotV = dot(shadowDirWorld, worldDir);

    // Do not use the HG-D phase as it amplifies flaws when visibility is missing
	vec2 phase = vec2(AirPhase(LdotV), DualLobePhase(LdotV, 0.7, -0.3, 0.25));

	float mieDensityMult = VF_MIE_DENSITY * 2e3 * (1.0 + wetness * VF_MIE_DENSITY_RAIN_MULT);

	#ifdef VF_TIME_FADE
		mieDensityMult *= max(wetness, sqr(1.0 - timeNoon) - timeSunset * 0.25);
	#endif

	// Precipitation makes local fog less wavelength-dependent while preserving its albedo.
	vec3 fogMieExtinction = desaturate(atmosphere.mieExtinction, wetness * 0.8) * mieDensityMult;
	vec3 fogMieScattering = desaturate(atmosphere.mieScattering, wetness * 0.8) * mieDensityMult;

	#ifdef PER_BIOME_FOG
		vec3 biomeAlbedo = mix(vec3(1.0), vec3(1.1, 0.9, 0.7), biomeSandstorm);
		biomeAlbedo = mix(biomeAlbedo, vec3(0.95, 1.1, 1.0), biomeGreenVapor);
		fogMieScattering *= biomeAlbedo;
	#endif

	mat2x3 fogExtinctionCoeff = mat2x3(
		atmosphere.rayleighScattering * (VF_RAYLEIGH_DENSITY * 16.0),
		fogMieExtinction
	);

	mat2x3 fogScatteringCoeff = mat2x3(
		atmosphere.rayleighScattering * (VF_RAYLEIGH_DENSITY * 16.0),
		fogMieScattering
	);

	float uniformFog = (1.0 + wetness * VF_MIE_DENSITY_RAIN_MULT * 2.0) / maxDist;

	vec3 scatteringSun = vec3(0.0);
	vec3 scatteringSky = vec3(0.0);
	vec3 transmittance = vec3(1.0);

    for (float i = 0.0; i < stepCount; ++i) {
        vec2 t01 = vec2(i, i + 1.0) * stepInverse;

        // Square distribution
        t01 *= t01;
        t01 *= rayLength;

        float t = mix(t01.x, t01.y, dither);
        float dt = t01.y - t01.x;

		vec3 feetPlayerPos = startFeetPlayerPos + worldDir * t;

		vec2 stepDensity = CalculateFogDensity(feetPlayerPos, uniformFog);

		if (dot(stepDensity, vec2(1.0)) < EPS) continue; // Faster than maxOf()

	#if defined PASS_VOLUMETRIC_FOG
		vec3 shadowClipPos = shadowClipStart + shadowClipDir * t;
		vec3 shadowScreenPos = ShadowClipToScreenPos(shadowClipPos);
		#ifdef COLORED_VOLUMETRIC_FOG
			vec3 sampleShadow = vec3(1.0);
			if (saturate(shadowScreenPos) == shadowScreenPos) {
				ivec2 shadowTexel = ivec2(shadowScreenPos.xy * realShadowMapRes);
				sampleShadow = vec3(texture(shadowtex1, shadowScreenPos));

				float sampleDepth0 = step(shadowScreenPos.z, texelFetch(shadowtex0, shadowTexel, 0).x);
				if (sampleShadow.x != sampleDepth0) {
					vec3 shadowColorSample = cube(texelFetch(shadowcolor0, shadowTexel, 0).rgb);
					sampleShadow = shadowColorSample * (sampleShadow - sampleDepth0) + vec3(sampleDepth0);
				}
			}
		#else
			float sampleShadow = 1.0;
			if (saturate(shadowScreenPos) == shadowScreenPos) {
				sampleShadow = texture(shadowtex1, shadowScreenPos);
			}
		#endif
	#else
		float sampleShadow = 1.0;
	#endif

		#ifdef VF_CLOUD_SHADOWS
			vec2 cloudShadowUv = FeetPlayerToCloudShadowScreenPos(feetPlayerPos).xy;

			if (saturate(cloudShadowUv) == cloudShadowUv) {
				float cloudShadow = texture(cloudShadowTex, cloudShadowUv).x;
				sampleShadow *= cloudShadow;
			}
		#endif

		// Raymarch sunlight transmittance
		vec2 opticalDepthSun = vec2(0.0);

		float stepSize = 4.0;
		vec3 lightFeetPlayerPos = feetPlayerPos;
		for (uint j = 0u; j < 3u; ++j) {
			stepSize *= 1.5;
			lightFeetPlayerPos += shadowDirWorld * stepSize;

			vec2 density = CalculateFogDensity(lightFeetPlayerPos, uniformFog);
			opticalDepthSun += density * stepSize;
		}
        vec3 transmittanceToSun = exp(-fogExtinctionCoeff * opticalDepthSun) * sampleShadow;

		vec3 stepExtinction = fogExtinctionCoeff * stepDensity;
		vec3 stepTransmittance = exp(-dt * stepExtinction);

		vec3 stepIntegral = transmittance * oms(stepTransmittance) / maxEps(stepExtinction);

		// https://zhuanlan.zhihu.com/p/457997155
		float fms = 0.9 * oms(exp2(-256.0 * mean(stepExtinction)));
		vec2 msEnergy = phase + uniformPhase * fms / oms(fms);

		scatteringSun += fogScatteringCoeff * (stepDensity * msEnergy) * stepIntegral * transmittanceToSun;
		scatteringSky += fogScatteringCoeff * stepDensity * stepIntegral;

		transmittance *= stepTransmittance;

		// Break if the transmittance is too small (optimization)
		if (dot(transmittance, vec3(1.0)) < 1e-3) break;
	}

	#ifndef VF_CLOUD_SHADOWS
		scatteringSun *= 1.0 - wetness * CLOUD_SHADOW_STRENGTH;
	#endif
	#if !defined PASS_VOLUMETRIC_FOG
		scatteringSun *= eyeSkylightSmooth;
	#endif

	scatteringSky *= eyeSkylightSmooth;

	// Apply rainbows
	#ifdef RAINBOWS
		float visibility = wetness * oms(rainStrength);
		if (visibility > EPS) {
			float distanceFade = saturate(rayLength / maxDist) * visibility;
			scatteringSun *= 1.0 + RenderRainbows(LdotV) * distanceFade;
		}
	#endif

	vec3 scattering = scatteringSun * global.directIlluminance;
	scattering += scatteringSky * rPI * global.skyUpIlluminance;

	return mat2x3(scattering, transmittance);
}

#endif // INCLUDE_LIB_ATMOSPHERE_ATMOSPHERIC_FOG
