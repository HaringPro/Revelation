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

out vec2 texCoord;
out vec3 vectorData; // Wave coordinates and face index for water, vertex tint otherwise

flat out uint materialID;

//======// Attribute //===========================================================================//

in vec4 mc_Entity;
in vec2 mc_midTexCoord;

//======// Uniform //=============================================================================//

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/Transform.glsl"
#include "/lib/lighting/shadow/Common.glsl"
#include "/lib/surface/Foliage.glsl"

// Use the actual wave plane even on the vertical walls of a water volume.
vec3 WaterShadowPosition(vec3 p, vec3 face) {
	if (face.y > 0.5) return vec3(p.xz, 0.0);
	return face.x > face.z ? vec3(p.yz, 1.0) : vec3(p.xy, 2.0);
}

//======// Main //================================================================================//
void main() {
	if (blockEntityId == MATERIAL_PROPERTY_BASE + int(MAT_BEACON)) {
		gl_Position = vec4(-1.0);
		return;
	}

	#ifdef SHADOW_BACKFACE_CULLING
		if ((gl_NormalMatrix * gl_Normal).z < 0.0) {
			gl_Position = vec4(-1.0);
			return;
		}
	#endif

	texCoord = vec2(gl_TextureMatrix[0] * gl_MultiTexCoord0);

	vec3 shadowViewPos = transMAD(gl_ModelViewMatrix, gl_Vertex.xyz);

	materialID = DecodeMaterialID(int(mc_Entity.x));
	if (materialID == MAT_WATER) {
		vec3 world = FeetPlayerToWorldPos(transMAD(shadowModelViewInverse, shadowViewPos));
		vec3 face = abs(mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal));
		vectorData = WaterShadowPosition(world, face);
	} else {
		vectorData = gl_Color.rgb;
	}

	if (materialID == MAT_LEAVES || materialID >= MATERIAL_ROOTED_BASE) {
		vec3 feetPlayerPos = transMAD(shadowModelViewInverse, shadowViewPos);
		float skylight = saturate((gl_MultiTexCoord1.y - 8.0) * rcp(232.0));
		ApplyFoliageDisplacement(feetPlayerPos, materialID, skylight, step(gl_MultiTexCoord0.y, mc_midTexCoord.y));
		shadowViewPos = transMAD(shadowModelView, feetPlayerPos);
	}

	gl_Position.xyz = DistortShadowClipPos(projMAD(gl_ProjectionMatrix, shadowViewPos));
	gl_Position.w = 1.0;
}
