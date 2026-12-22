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

out vec4 vertColor;
out vec2 lightmap;
flat out uint materialID;

out vec3 feetPlayerPos;

//======// Attribute //===========================================================================//

in vec4 mc_Entity;
in vec4 at_tangent;

//======// Uniform //=============================================================================//

#include "/lib/universal/VertexTransform.glsl"

//======// Function //============================================================================//

#define PHYSICS_OCEAN_SUPPORT
#ifdef PHYSICS_OCEAN_SUPPORT
#endif

#ifdef PHYSICS_OCEAN
	#define PHYSICS_VERTEX
	#include "/lib/water/PhysicsOceans.glsl"
#endif

//======// Main //================================================================================//
void main() {
	lightmap = mat2(gl_TextureMatrix[1]) * gl_MultiTexCoord1.xy + gl_TextureMatrix[1][3].xy;
	lightmap = saturate((lightmap - 0.03125) * 1.06667);
	lightmap.x = 0.0;

	vertColor = gl_Color;

	materialID = dhMaterialId == DH_BLOCK_WATER ? MAT_WATER : MAT_GLASS;

	vec3 modelPos = gl_Vertex.xyz;
	#ifdef PHYSICS_OCEAN
		// basic texture to determine how shallow/far away from the shore the water is
		physics_localWaviness = texelFetch(physics_waviness, ivec2(modelPos.xz) - physics_textureOffset, 0).r;
		modelPos.y += physics_waveHeight(modelPos.xz, PHYSICS_ITERATIONS_OFFSET, physics_localWaviness, physics_gameTime);
		physics_localPosition = modelPos;
	#endif
	gl_Position = ModelToClipPos(modelPos, feetPlayerPos);
}
