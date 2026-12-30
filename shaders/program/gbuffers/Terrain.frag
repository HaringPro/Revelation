/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"
#include "/lib/surface/Emission.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 6,7,8 */
layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec4 materialOut;
layout(location = 2) out vec4 normalOut;

#ifdef PARALLAX
/* RENDERTARGETS: 6,7,8,12 */
layout(location = 3) out float parallaxOffsetOut;
#endif

//======// Input //===============================================================================//

flat in uint normalPack;
#if defined MC_NORMAL_MAP || defined AUTO_GENERATED_NORMAL
flat in uint tangentPack;
#endif

in vec3 vertColor;
in vec2 texCoord;
in vec2 lightmap;
flat in uint materialID;

#ifdef PARALLAX
	flat in ivec4 tileRect;
	flat in int tileMaxMip;
#elif defined AUTO_GENERATED_NORMAL
	flat in vec4 tileBounds;
#endif

//======// Uniform //=============================================================================//

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/Random.glsl"
#include "/lib/universal/Transform.glsl"

#ifdef PARALLAX
	#include "/lib/surface/Parallax.glsl"
#endif

#ifdef RAIN_PUDDLES
	#include "/lib/surface/RainPuddle.glsl"
#endif

#ifdef AUTO_GENERATED_NORMAL
	vec4 SampleAutoNormalAlbedo(vec2 uv, vec2 dx, vec2 dy) {
		return textureGrad(gtexture, mix(tileBounds.xy, tileBounds.zw, fract(uv)), dx, dy);
	}

	vec3 AutoGenerateNormal(vec2 deltaUv1, vec2 deltaUv2) {
		vec2 tileScale = tileBounds.zw - tileBounds.xy;
		vec2 quadSize = tileScale * vec2(atlasSize);
		if (minOf(quadSize) < EPS) return vec3(0.0, 0.0, 1.0);
		vec2 localCoord = (texCoord - tileBounds.xy) / tileScale;
		vec2 bias = (16.0 / AGN_RESOLUTION) / quadSize;

		// Sample albedo
		vec4 sampleR = SampleAutoNormalAlbedo(localCoord + vec2(bias.x, 0.0), deltaUv1, deltaUv2);
		vec4 sampleL = SampleAutoNormalAlbedo(localCoord - vec2(bias.x, 0.0), deltaUv1, deltaUv2);
		vec4 sampleU = SampleAutoNormalAlbedo(localCoord + vec2(0.0, bias.y), deltaUv1, deltaUv2);
		vec4 sampleD = SampleAutoNormalAlbedo(localCoord - vec2(0.0, bias.y), deltaUv1, deltaUv2);

		// Evaluate heights from albedo luminance
		float heightR = luminance(sampleR.rgb * sampleR.a);
		float heightL = luminance(sampleL.rgb * sampleL.a);
		float heightU = luminance(sampleU.rgb * sampleU.a);
		float heightD = luminance(sampleD.rgb * sampleD.a);

		// Compute tangent-space normal from height differences
		float deltaX = (heightL - heightR) * quadSize.x * AGN_STRENGTH;
		float deltaY = (heightD - heightU) * quadSize.y * AGN_STRENGTH;

		// Normalize
		return normalize(vec3(deltaX, deltaY, 32.0));
	}
#endif

//======// Main //================================================================================//
void main() {
	#if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
		if (any(greaterThanEqual(gl_FragCoord.xy, scaledViewSize))) {
			discard;
		}
	#endif

	vec2 deltaUv1 = dFdx(texCoord);
	vec2 deltaUv2 = dFdy(texCoord);
	float dither = BlueNoise(ivec2(gl_FragCoord.xy), frameCounter);

	normalOut.xy = unpackSnorm2x16(normalPack);
	vec3 worldGeoNormal = OctDecodeSnorm(normalOut.xy);

	// Construct TBN matrix
	#if defined MC_NORMAL_MAP || defined AUTO_GENERATED_NORMAL
		vec3 worldTangent = UnpackSnorm3x10(tangentPack);
		vec3 worldBitangent = cross(worldTangent, worldGeoNormal);
        worldBitangent *= 1.0 - 2.0 * float(bitfieldExtract(tangentPack, 30, 1));
		mat3 tbnMatrix = mat3(worldTangent, worldBitangent, worldGeoNormal);
	#endif

	vec3 viewPos = ScreenToViewPos(gl_FragCoord.xy * scaledTexelSize, -1.0 / gl_FragCoord.w);
	vec3 eyePlayerPos = ViewToEyePlayerPos(viewPos);
	vec2 realTexCoord = texCoord;

	#ifdef PARALLAX
		ParallaxSurface surface = EvaluateParallax(texCoord, tileRect, tileMaxMip, deltaUv1, deltaUv2, eyePlayerPos * tbnMatrix);
		realTexCoord = surface.uv;
		eyePlayerPos *= 1.0 + surface.travel;

		float hitZ = viewPos.z * (1.0 + surface.travel);
		parallaxOffsetOut = max0(ViewZToScreenDepth(hitZ) - gl_FragCoord.z);
	#endif

	#if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
		deltaUv1 *= renderScale.x;
		deltaUv2 *= renderScale.y;
	#endif

	vec4 albedo = textureGrad(gtexture, realTexCoord, deltaUv1, deltaUv2);

	#if !TERRAIN_SOLID
		if (albedo.a < alphaTestRef) discard;
	#endif

	#if defined MC_NORMAL_MAP || defined AUTO_GENERATED_NORMAL
		#ifdef AUTO_GENERATED_NORMAL
			vec3 tangentNormal = AutoGenerateNormal(deltaUv1, deltaUv2);
		#else
			vec3 tangentNormal = textureGrad(normals, realTexCoord, deltaUv1, deltaUv2).xyz;
			DecodeNormalTex(tangentNormal);
			#if TEXTURE_FORMAT != 0
				// Allow one quantization step for neutral RGB8 normal maps.
				if (sdot(tangentNormal) <= sqr(2.0 * rcp255)) tangentNormal = vec3(0.0, 0.0, 1.0);
			#endif
			#if defined PARALLAX && defined PARALLAX_BASED_NORMAL
				// Rotate the authored normal into the local relief frame.
				vec3 n = surface.normal + vec3(0.0, 0.0, 1.0);
				vec3 detail = tangentNormal * vec3(-1.0, -1.0, 1.0);
				tangentNormal = n * (dot(n, detail) / n.z) - detail;
			#endif
		#endif
		vec3 worldNormal = tbnMatrix * tangentNormal;
	#else
		vec3 worldNormal = worldGeoNormal;
	#endif

	albedoOut = vec4(albedo.rgb * vertColor, 1.0);

	#ifdef WHITE_WORLD
		albedoOut = vec4(1.0);
	#endif

	vec3 feetPlayerPos = EyePlayerToFeetPlayerPos(eyePlayerPos);
	materialOut.x = Pack2x8U(lightmap, dither);
	materialOut.y = WriteBuiltinMaterial(materialID, albedoOut.rgb, fract(FeetPlayerToWorldPos(feetPlayerPos)));

	#if defined MC_SPECULAR_MAP
		vec4 specularTex = textureGrad(specular, realTexCoord, deltaUv1, deltaUv2);
	#else
		vec4 specularTex = vec4(0.0);
	#endif

	// Compute rain puddles
	#if defined RAIN_PUDDLES && defined DIMENSION_OVERWORLD
		if (wetnessCustom > EPS) {
			ApplyRainPuddleMaterial(albedoOut.rgb, specularTex.rgb, feetPlayerPos, worldNormal, worldGeoNormal, lightmap.y);
		}
	#endif

	normalOut.zw = OctEncodeSnorm(worldNormal);

	materialOut.z = Pack2x8U(specularTex.xy);
	materialOut.w = Pack2x8U(specularTex.zw);
}
