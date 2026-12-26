// Map the linear thread index to 2D Morton order.
uvec2 RemapThread8x8(uint idx) {
	return uvec2((((idx >> 2) & 0x7) & 0xFFFE) | (idx & 0x1), ((idx >> 1) & 0x3) | (((idx >> 3) & 0x7) & 0xFFFC));
}

uvec2 RemapThread16x16(uint idx) {
	return RemapThread8x8(idx & 63) + (uvec2((idx >> 6) & 1, idx >> 7) << 3);
}

//================================================================================================//

// https://developer.nvidia.com/blog/optimizing-compute-shaders-for-l2-locality-using-thread-group-id-swizzling/
// https://github.com/LouisBavoil/ThreadGroupIDSwizzling/blob/master/ThreadGroupTilingX.hlsl

// Walk a vertical strip of workgroups at a time. Handle a partial final strip.
uvec2 ThreadGroupTilingX(uvec2 grid, uvec2 groupSize, uint tileWidth, uvec2 localID, uvec2 groupID) {
	uint index = groupID.y * grid.x + groupID.x;
	uint first = index / (tileWidth * grid.y) * tileWidth;
	uint localIndex = index - first * grid.y;
	uint width = min(tileWidth, grid.x - first);
	uvec2 group = uvec2(first + localIndex % width, localIndex / width);
	return group * groupSize + localID;
}
