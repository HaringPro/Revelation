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

out vec3 feetPlayerPos;

out vec4 vertColor;
out vec2 texCoord;
out vec2 lightmap;

//======// Uniform //=============================================================================//

#include "/lib/universal/VertexTransform.glsl"

//======// Main //================================================================================//
void main() {
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0);
	lightmap = saturate((gl_MultiTexCoord1.xy - 8.0) * rcp(232.0));

	#if GBUFFER_BEACONBEAM
		lightmap.x = 1.0;
	#endif

	vertColor = gl_Color;

	gl_Position = ModelToClipPos(gl_Vertex.xyz, feetPlayerPos);
}
