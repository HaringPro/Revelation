/*
--------------------------------------------------------------------------------

	Revelation Shaders

	Copyright (C) 2026 HaringPro
	Apache License 2.0

--------------------------------------------------------------------------------
*/

#define PASS_SHADOW

//======// Utility //=============================================================================//

#include "/lib/Utility.glsl"

//======// Output //==============================================================================//

layout(location = 0) out vec3 shadowcolor0Out;
layout(location = 1) out vec4 shadowcolor1Out;

//======// Input //===============================================================================//

in vec2 texCoord;
in vec3 vectorData; // World position in water, vertColor in other materials

flat in uint materialID;

//======// Uniform //=============================================================================//

uniform sampler2D tex;

#include "/lib/universal/Uniform.glsl"

//======// Function //============================================================================//

#include "/lib/universal/Random.glsl"

#include "/lib/water/WaterWave.glsl"

//======// Main //================================================================================//
void main() {
	if (materialID == MAT_WATER) {
		vec3 tangentNormal = CalculateWaterTangentNormal(vectorData.xz);
		shadowcolor1Out = vec4(tangentNormal.xzy * 0.5 + 0.5, 1.0);
	} else {
		vec4 albedo = texture(tex, texCoord);
		if (albedo.a < max(0.01, alphaTestRef)) discard;

		if (albedo.a < 254.5 / 255.0) {
            albedo.rgb *= 1.0 - 0.125 * albedo.a;
			shadowcolor0Out = pow(albedo.rgb * vectorData, vec3(approxSqrt(albedo.a + 0.25)));
		}

		shadowcolor1Out.w = 0.0;
	}
}
