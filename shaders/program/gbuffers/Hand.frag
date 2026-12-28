/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

/* RENDERTARGETS: 6,7,8 */
layout(location = 0) out vec4 albedoOut;
layout(location = 1) out uvec4 materialOut;
layout(location = 2) out vec4 normalOut;

#if defined PARALLAX && defined PARALLAX_SHADOW && GBUFFERS_HAND
/* RENDERTARGETS: 6,7,8,12 */
layout(location = 3) out float parallaxOffsetOut;
#endif

//======// Input //===============================================================================//

flat in uint normalPack;
#if defined MC_NORMAL_MAP
flat in uint tangentPack;
#endif

in vec4 vertColor;
in vec2 texCoord;
in vec2 lightmap;

//======// Uniform //=============================================================================//

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;

uniform float alphaTestRef;

uniform vec2 scaledViewSize;

#if GBUFFERS_HAND && EMISSIVE_MODE < 2
uniform int currentRenderedItemId;
#include "/lib/surface/Emission.glsl"

uint HandEmission(vec3 rgb) {
	// Iris supplies the default block-state ID for block items and the item ID for sprites such as buckets.
	uint profile = DecodeMaterialID(currentRenderedItemId);
	if (currentRenderedItemId == 20001) profile = MAT_BERRIES;
	if (currentRenderedItemId == 20025) profile = MAT_LAVA_CAULDRON;
	// The placed beacon uses block-local coordinates. Its item model has a cyan core inside a glass shell.
	if (profile == MAT_BEACON) profile = rgb.g > 0.94 || rgb.g - rgb.r > 0.36 ? MAT_LAMP : MAT_SOLID;
	return WriteBuiltinMaterial(profile, rgb, vec3(0.0));
}
#endif

//======// Main //================================================================================//
void main() {
    #if (RENDER_SCALE_1000X != 1000) || SR_ENABLE
        if (any(greaterThanEqual(gl_FragCoord.xy, scaledViewSize))) {
            discard;
        }
    #endif

	vec4 albedo = texture(gtexture, texCoord) * vertColor;

	if (albedo.a < alphaTestRef) discard;

	#ifdef WHITE_WORLD
		albedo.rgb = vec3(1.0);
	#endif

	albedoOut = albedo;

	materialOut.x = Pack2x8U(lightmap);
	#if GBUFFERS_PARTICLES_TRANSLUCENT
		materialOut.y = MAT_TRANSLUCENT_PARTICLE;
	#elif GBUFFERS_HAND_WATER
		materialOut.y = MAT_GLASS;
	#else
		materialOut.y = MAT_SOLID;
        #if EMISSIVE_MODE < 2
            materialOut.y = HandEmission(albedo.rgb);
        #endif
	#endif

	#if defined MC_SPECULAR_MAP && GBUFFERS_HAND
		vec4 specularTex = texture(specular, texCoord);
		materialOut.z = Pack2x8U(specularTex.xy);
		materialOut.w = Pack2x8U(specularTex.zw);
	#else
		materialOut.zw = uvec2(0);
	#endif

	normalOut.xy = unpackSnorm2x16(normalPack);
	vec3 worldGeoNormal = OctDecodeSnorm(normalOut.xy);

	#if defined MC_NORMAL_MAP && !GBUFFERS_PARTICLES_TRANSLUCENT
		// Construct TBN matrix
		vec3 worldTangent = UnpackSnorm3x10(tangentPack);
		vec3 worldBitangent = cross(worldTangent, worldGeoNormal);
        worldBitangent *= 1.0 - 2.0 * float(bitfieldExtract(tangentPack, 30, 1));
		mat3 tbnMatrix = mat3(worldTangent, worldBitangent, worldGeoNormal);

		vec3 tangentNormal = texture(normals, texCoord).rgb;
		DecodeNormalTex(tangentNormal);
		normalOut.zw = OctEncodeSnorm(tbnMatrix * tangentNormal);
	#else
		normalOut.zw = normalOut.xy;
	#endif

	#if defined PARALLAX && defined PARALLAX_SHADOW && GBUFFERS_HAND
		parallaxOffsetOut = 0.0;
	#endif
}
