#if !defined INCLUDE_LIB_SURFACE_RAIN_PUDDLE
#define INCLUDE_LIB_SURFACE_RAIN_PUDDLE

#include "/lib/surface/Ripple.glsl"

struct RainSurface {
	float coverage;
	vec3 normal;
};

RainSurface EvaluateRainSurface(vec3 playerPos, vec3 normal, vec3 geoNormal, float skylight) {
	// The four weighted noise terms reach at most 0.8 before wetness is applied.
	if (wetnessCustom <= 0.5 || skylight <= 0.8) return RainSurface(0.0, normal);

	vec3 minecraftPos = playerPos + cameraPosition;
	vec2 puddlePos = (minecraftPos.xz - minecraftPos.y * 0.1) * RAIN_PUDDLE_SCALE;

	// Use the same fixed noise field in the terrain and translucent lighting passes.
	float noise = textureLod(noisetex, puddlePos, 0.0).z;
	noise += textureLod(noisetex, puddlePos * 0.7, 0.0).z;
	noise += textureLod(noisetex, puddlePos * 0.3, 0.0).z * 2.0;
	noise = saturate(noise * 0.2) * wetnessCustom;

	float coverage = smoothstep(0.4, 0.6, noise) * saturate(geoNormal.y * 0.5 + 0.5);
	coverage *= saturate(skylight * 5.0 - 4.0);
	if (coverage < EPS) return RainSurface(0.0, normal);

	vec2 rippleSlope = RainRipplesActive() ? RippleSlope(playerPos, geoNormal) * noise : vec2(0.0);
	vec3 puddleNormal = normalize(mix(normal, vec3(rippleSlope, 1.0).xzy, coverage));
	return RainSurface(coverage, puddleNormal);
}

void ApplyRainPuddleMaterial(inout vec3 albedo, inout vec3 specTex, vec3 playerPos, inout vec3 normal, vec3 geoNormal, float skylight) {
	RainSurface rain = EvaluateRainSurface(playerPos, normal, geoNormal, skylight);
	if (rain.coverage < EPS) return;

	#if defined MC_SPECULAR_MAP && TEXTURE_FORMAT == 0
		// https://shaderlabs.org/wiki/LabPBR_Material_Standard
		float porosity = saturate(specTex.b * (255.0 / 64.0) - step(64.5, specTex.b * 255.0));
	#else
		const float porosity = 0.25;
	#endif

	// Apply wetness to albedo
	float darkness = rain.coverage * porosity * 0.5;
	albedo = pow(albedo, vec3(1.0 + darkness)) * saturate(1.0 - darkness);
	normal = rain.normal;
	specTex.r = mix(specTex.r, RAIN_PUDDLE_SMOOTHNESS, rain.coverage);
}

#endif // INCLUDE_LIB_SURFACE_RAIN_PUDDLE
