#if !defined INCLUDE_LIB_LIGHTING_SSR
#define INCLUDE_LIB_LIGHTING_SSR

#include "/lib/lighting/SSRT.glsl"
#include "/lib/universal/MonteCarlo.glsl"

#if defined DIMENSION_NETHER
#include "/lib/atmosphere/NetherFog.glsl"
#endif

vec4 CalculateSpecularReflections(Material material, vec3 worldNormal, vec3 worldDir, vec3 viewPos, float skylight, float dither) {
	viewPos += WorldToViewDir(worldNormal) * saturate(length(viewPos) * 3e-4);

	vec3 worldHalfDir = worldNormal;
    #ifdef ROUGH_REFLECTIONS
	if (!material.mirrorMask) {
		mat3 tbnMatrix = BuildOrthonormalBasis(worldNormal);

		vec2 noise = SampleStbnVec2(ivec2(gl_FragCoord.xy), frameCounter + 3);
		worldHalfDir = tbnMatrix * SampleVisibleGGX(-worldDir * tbnMatrix, material.roughness, noise);
	}
    #endif
	vec3 reflectedWorldDir = reflect(worldDir, worldHalfDir);

	float NdotL = dot(worldNormal, reflectedWorldDir);
	if (NdotL < EPS) return vec4(0.0);

	vec4 reflection = vec4(0.0, 0.0, 0.0, FP16_MAX);

    #if defined DIMENSION_NETHER
        vec3 feetPlayerPos = ViewToFeetPlayerPos(viewPos);
        reflection.rgb = RaymarchNetherFog(feetPlayerPos, feetPlayerPos + reflectedWorldDir * lodRenderDist, dither, 16)[0];
    #else
	if (skylight > EPS && isEyeInWater == 0) {
		vec3 skyRadiance = textureBicubic(skyEnvMapTex, saturate(ProjectSkyMap(reflectedWorldDir))).rgb;
		reflection.rgb = skyRadiance * smoothstep(0.3, 0.7, skylight);
	}
    #endif

	uint stepCount = uint(SSRT_MAX_SAMPLES * oms(material.roughness * 0.5));
    vec3 hitScreenPos;
	if (ScreenSpaceRaytrace(viewPos, WorldToViewDir(reflectedWorldDir), dither, stepCount, hitScreenPos)) {
		float edgeFade = hitScreenPos.x * hitScreenPos.y * oms(hitScreenPos.x) * oms(hitScreenPos.y);
		edgeFade *= 1e2 + cube(saturate(1.0 - gbufferModelViewInverse[2].y)) * 1e3;
		reflection.rgb += (texture(colortex4, scaleScreenUv(hitScreenPos.xy)).rgb - reflection.rgb) * saturate(edgeFade);

		ivec2 texel = uvToTexelScaled(hitScreenPos.xy);
		vec3 hitViewPos = ScreenToViewPos(hitScreenPos.xy, FetchSceneDepth(texel));
		reflection.a = distance(hitViewPos, viewPos);
	}

	return reflection;
}

#endif // INCLUDE_LIB_LIGHTING_SSR
