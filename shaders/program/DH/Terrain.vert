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

flat out vec3 worldGeoNormal;
out vec3 feetPlayerPos;

out vec3 vertColor;
out vec2 lightmap;
flat out uint materialID;

//======// Attribute //===========================================================================//

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_tangent;

//======// Uniform //=============================================================================//

#include "/lib/universal/VertexTransform.glsl"

//======// Main //================================================================================//
void main() {
	vertColor = gl_Color.rgb;

	lightmap = mat2(gl_TextureMatrix[1]) * gl_MultiTexCoord1.xy + gl_TextureMatrix[1][3].xy;
	lightmap = saturate((lightmap - 0.03125) * 1.06667);

	materialID = dhMaterialId == DH_BLOCK_LEAVES ? MAT_LEAVES : MAT_SOLID;
	#ifdef DH_BLOCK_LAVA
		if (dhMaterialId == DH_BLOCK_LAVA) materialID = MAT_FIRE;
	#endif
	#ifdef DH_BLOCK_ILLUMINATED
		if (dhMaterialId == DH_BLOCK_ILLUMINATED) materialID = MAT_LAMP;
	#endif

	worldGeoNormal = ModelToWorldDir(gl_Normal);

	gl_Position = ModelToClipPos(gl_Vertex.xyz, feetPlayerPos);
}
