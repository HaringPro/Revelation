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

#if defined PARALLAX || defined AUTO_GENERATED_NORMAL
	flat out vec2 tileScale;
	flat out vec2 tileOffset;
#endif

//======// Attribute //===========================================================================//

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_tangent;

//======// Uniform //=============================================================================//

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/VertexTransform.glsl"
#include "/lib/universal/Transform.glsl"
#include "/lib/surface/Foliage.glsl"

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
        vec2 halfSize = abs(texCoord - mc_midTexCoord);
		tileScale = halfSize * 2.0;
		tileOffset = mc_midTexCoord - halfSize;
	#endif

	vec3 viewPos = FeetPlayerToViewPos(feetPlayerPos);
	gl_Position = ViewToClipPos(viewPos);
}
