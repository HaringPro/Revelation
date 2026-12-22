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

#if defined MC_NORMAL_MAP
	out mat3 tbnMatrix;
#else
	out vec3 worldGeoNormal;
#endif

out vec4 vertColor;
out vec2 texCoord;
out vec2 lightmap;
flat out uint materialID;

//======// Attribute //===========================================================================//

in vec4 at_tangent;

//======// Uniform //=============================================================================//

uniform int entityId;

#include "/lib/universal/VertexTransform.glsl"

//======// Main //================================================================================//
void main() {
	#if 0
	// Kill the nametag
	if (clamp(gl_Color.a, 0.24, 0.254) == gl_Color.a) {
		gl_Position = vec4(-1.0);
		return;
	}
	#endif

	vertColor = gl_Color;
	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0);

	lightmap = saturate((gl_MultiTexCoord1.xy - 8.0) * rcp(232.0));

	gl_Position = ModelToClipPos(gl_Vertex.xyz);

	#if defined MC_NORMAL_MAP
		tbnMatrix[2] = ModelToWorldDir(gl_Normal);
		tbnMatrix[0] = ModelToWorldDir(at_tangent.xyz);
		tbnMatrix[1] = signMul(cross(tbnMatrix[0], tbnMatrix[2]), at_tangent.w);
	#else
		worldGeoNormal = ModelToWorldDir(gl_Normal);
	#endif

	materialID = entityId == PHYSICS_SNOW_ENTITY_ID ? MAT_WEAK_SSS : DecodeMaterialID(entityId);
	if (materialID == MAT_GUARDIAN) {
		// Vanilla submits a constant fullbright lightmap and attack tint across each beam quad.
		bool beamDraw = lightmap.x > 0.99 && maxOf(vertColor.rgb) - minOf(vertColor.rgb) > 0.10;
		if (!beamDraw) materialID = MAT_SOLID;
	}
}
