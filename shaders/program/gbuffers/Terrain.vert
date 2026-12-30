/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

#define UNLABELLED_FOILAGE_DETECTION

//======// Output //==============================================================================//

flat out uint normalPack;
#if defined MC_NORMAL_MAP || defined AUTO_GENERATED_NORMAL
flat out uint tangentPack;
#endif

out vec3 vertColor;
out vec2 texCoord;
out vec2 lightmap;
flat out uint materialID;

#ifdef PARALLAX
	flat out ivec4 tileRect;
	flat out int tileMaxMip;
#elif defined AUTO_GENERATED_NORMAL
	flat out vec4 tileBounds;
#endif

//======// Attribute //===========================================================================//

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_tangent;

//======// Uniform //=============================================================================//

#ifdef PARALLAX
	uniform sampler2D gtexture;
	uniform sampler2D normals;
#endif

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/VertexTransform.glsl"
#include "/lib/universal/Transform.glsl"
#include "/lib/surface/Foliage.glsl"

#ifdef PARALLAX
	// Restrict sampling to aligned mip levels that cannot mix adjacent sprites.
	void PrepareParallaxTile(vec4 bounds) {
		ivec2 size = textureSize(normals, 0);
		tileRect = ivec4(round(bounds * vec4(size, size)));
		ivec2 span = tileRect.zw - tileRect.xy;
		tileMaxMip = -1;
		if (any(lessThan(tileRect.xy, ivec2(0))) || any(greaterThan(tileRect.zw, size)) ||
			any(lessThanEqual(span, ivec2(0))) || any(notEqual(size, textureSize(gtexture, 0)))) return;

		int alignment = findLSB(tileRect.x | tileRect.y | tileRect.z | tileRect.w | size.x | size.y);
		int levels = min(alignment, textureQueryLevels(normals) - 1);
		tileMaxMip = max(0, min(levels, findMSB(min(span.x, span.y)) - 2));
	}
#endif

//======// Main //================================================================================//
void main() {
	vertColor = gl_Color.rgb;
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0);

	lightmap = saturate((gl_MultiTexCoord1.xy - 8.0) * rcp(232.0));

	vec3 feetPlayerPos = ViewToFeetPlayerPos(ModelToViewPos(gl_Vertex.xyz));

	materialID = DecodeMaterialID(int(mc_Entity.x));

	// Unlabelled foliage detection
	#ifdef UNLABELLED_FOILAGE_DETECTION
		// Crossed plant quads are vertical and diagonal in block space.
		vec3 absModelNormal = abs(gl_Normal);
		if (mc_Entity.x < float(MATERIAL_PROPERTY_BASE) && absModelNormal.y < 0.02 && minOf(absModelNormal.xz) > 0.6) {
			materialID = MAT_STATIC_PLANT;
		}
	#endif

	// Encode normal and tangent
	vec3 worldGeoNormal = ModelToWorldDir(gl_Normal);
	normalPack = packSnorm2x16(OctEncodeSnorm(worldGeoNormal));
	#if defined MC_NORMAL_MAP || defined AUTO_GENERATED_NORMAL
		vec3 worldTangent = ModelToWorldDir(at_tangent.xyz);
		tangentPack = bitfieldInsert(PackSnorm3x10(worldTangent), uint(at_tangent.w < 0.0), 30, 1);
	#endif

	ApplyFoliageDisplacement(feetPlayerPos, materialID, lightmap.y, step(gl_MultiTexCoord0.y, mc_midTexCoord.y));

	#if defined PARALLAX || defined AUTO_GENERATED_NORMAL
		vec2 center = vec2(gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0));
		vec2 halfSize = abs(texCoord - center);
		#ifdef PARALLAX
			PrepareParallaxTile(vec4(center - halfSize, center + halfSize));
		#else
			tileBounds = vec4(center - halfSize, center + halfSize);
		#endif
	#endif

	vec3 viewPos = FeetPlayerToViewPos(feetPlayerPos);
	gl_Position = ViewToClipPos(viewPos);
}
