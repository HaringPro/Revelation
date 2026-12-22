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

flat out uint normalPack;
#if defined MC_NORMAL_MAP
flat out uint tangentPack;
#endif

out vec4 vertColor;
out vec2 texCoord;
out vec2 lightmap;

//======// Attribute //===========================================================================//

in vec4 at_tangent;

//======// Uniform //=============================================================================//

#include "/lib/universal/VertexTransform.glsl"

//======// Main //================================================================================//
void main() {
	vertColor = gl_Color;
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0);

	lightmap = saturate((gl_MultiTexCoord1.xy - 8.0) * rcp(232.0));

	gl_Position = ModelToClipPos(gl_Vertex.xyz);

	// Encode normal and tangent
	vec3 worldGeoNormal = ModelToWorldDir(gl_Normal);
	normalPack = packSnorm2x16(OctEncodeSnorm(worldGeoNormal));
	#if defined MC_NORMAL_MAP
		vec3 worldTangent = ModelToWorldDir(at_tangent.xyz);
		tangentPack = bitfieldInsert(PackSnorm3x10(worldTangent), uint(at_tangent.w < 0.0), 30, 1);
	#endif
}
