#!/usr/bin/env python3
# /// script
# dependencies = ["moderngl==5.12.0"]
# ///
"""Bake the signed RG8 ripple volumes with GenRippleLUT.comp and OpenGL 4.3.

Run 'uv run scripts/generate_ripple_lut.py' or install moderngl and use Python.
Use --check on the same GPU/driver to compare without modifying any files.
"""

from __future__ import annotations

import argparse
import re
from pathlib import Path

import moderngl


SHADERS = Path(__file__).resolve().parents[1] / "shaders"
OUTPUT = SHADERS / "texture/ripple"
GL_RG8_SNORM = 0x8F95
FILTERING = '{\n\t"texture": {\n\t\t"blur": true,\n\t\t"clamp": false\n\t}\n}\n'


def expand(path: Path) -> str:
    return re.sub(
        r'(?m)^[ \t]*#include[ \t]+"/([^"]+)"[ \t]*$',
        lambda match: expand(SHADERS / match[1]),
        path.read_text(encoding="utf-8"),
    )


def layout_vector(source: str, name: str) -> tuple[int, ...]:
    """Read literal dimensions and offsets from the shared GLSL layout."""
    match = re.search(rf"\b{name}\s*=\s*ivec[23]\(([\d, ]+)\)", source)
    if not match:
        raise ValueError(f"Missing ripple layout constant: {name}")
    return tuple(map(int, match[1].split(",")))


def check_seam(data: bytes, size: tuple[int, ...], shift: tuple[int, int]) -> None:
    """The last slice must equal the reflected, translated first slice."""
    width, height, depth = size
    dx, dy = shift
    slopes = memoryview(data).cast("b")
    frame = width * height * 2
    if len(data) != frame * depth or not any(data):
        raise ValueError("Invalid ripple volume")
    for y in range(height):
        row = (y + dy) % height
        for x in range(width):
            first = 2 * (row * width + (dx - x) % width)
            last = 2 * (y * width + x) - frame
            if slopes[last] != -slopes[first] or slopes[last + 1] != slopes[first + 1]:
                raise ValueError(f"Discontinuous ripple loop at {x}, {y}")


def bake(ctx: moderngl.Context, source: str) -> dict[str, bytes]:
    fine_size = layout_vector(source, "rippleFineSize")
    coarse_size = layout_vector(source, "rippleCoarseSize")
    sx, sy, st = layout_vector(source, "rippleStride")
    dx, dy = layout_vector(source, "rippleShift")
    w, h, frames = coarse_size
    if fine_size != (w * sx, h * sy, (frames - 1) * st + 1):
        raise ValueError("Ripple volumes must sample the same positions and time endpoints")

    program = ctx.compute_shader("#version 430 core\n" + source)
    # Bind the 16-bit storage as RG8_SNORM for imageStore and read the signed bytes verbatim.
    fine = ctx.texture3d(fine_size, 2, dtype="i1")
    coarse = ctx.texture3d(coarse_size, 2, dtype="i1")
    try:
        for unit, volume in enumerate((fine, coarse)):
            volume.bind_to_image(unit, read=False, write=True, format=GL_RG8_SNORM)
        program.run((fine.width + 7) // 8, (fine.height + 7) // 8, fine.depth)
        ctx.memory_barrier()
        fine_data = fine.read(alignment=1)
        coarse_data = coarse.read(alignment=1)
        error = ctx.error
        if error != "GL_NO_ERROR":
            raise RuntimeError(error)
        check_seam(fine_data, fine_size, (dx * sx, dy * sy))
        check_seam(coarse_data, coarse_size, (dx, dy))
        return {"Fine.bin": fine_data, "Coarse.bin": coarse_data}
    finally:
        fine.release()
        coarse.release()
        program.release()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the existing files without writing")
    args = parser.parse_args()
    source = expand(SHADERS / "program/setup/GenRippleLUT.comp")
    ctx = moderngl.create_standalone_context(require=430)
    print(ctx.info["GL_RENDERER"])
    if not args.check:
        OUTPUT.mkdir(parents=True, exist_ok=True)
    try:
        textures = bake(ctx, source)
    finally:
        ctx.release()
    for name, data in textures.items():
        path = OUTPUT / name
        metadata = OUTPUT / (name + ".mcmeta")
        if args.check:
            if path.read_bytes() != data or metadata.read_text(encoding="utf-8") != FILTERING:
                raise SystemExit(f"Ripple texture or filtering differs: {name}")
        else:
            path.write_bytes(data)
            metadata.write_text(FILTERING, encoding="utf-8")
        print(f"{name}: {len(data):,} bytes")


if __name__ == "__main__":
    main()
