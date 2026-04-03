package main

import "core:container/small_array"
import "core:fmt"
import rl "vendor:raylib"
import rlgl "vendor:raylib/rlgl"
import "core:math"
import "core:math/linalg"

camera: rl.Camera2D

CELL_SIZE :: 1.0
WIDTH :: 45
HEIGHT :: 36

vec2 :: [2]f32
vec3 :: [3]f32
ivec2 :: [2]i32

grid: [WIDTH][HEIGHT]struct {
	p, v: vec2,
}

Constraint :: struct {
	p1, p2: ivec2,
	rest_len: f32,
	stiffness: f32,
}
constraints: [dynamic]Constraint

Bulge :: struct {
	p: vec2,
	strength: f32,
	radius: f32,
	attached: Maybe(ivec2),
}
bulges: [dynamic]Bulge
selected_bulge: int

ITERATIONS :: 10

DAMPING :: 0.01
STIFFNESS :: 220.0

DEFAULT_BULGE_RADIUS :: 8.0
DEFAULT_BULGE_STRENGTH :: 400.0

main :: proc() {
	
	// init raylib
    rl.SetConfigFlags({.WINDOW_UNDECORATED, .WINDOW_RESIZABLE, .MSAA_4X_HINT}); 
	rl.InitWindow(1280, 720, "Constraints")
	defer rl.CloseWindow()

	// load texture
	image := rl.LoadImage("img.png")
	texture := rl.LoadTextureFromImage(image)
	rl.UnloadImage(image)
	defer rl.UnloadTexture(texture)

	// shader
	shader := rl.LoadShader(nil, "aces.fs")
	defer rl.UnloadShader(shader)

	// target
	render := rl.LoadRenderTexture(texture.width, texture.height)
	defer rl.UnloadRenderTexture(render)


	// init grid
	for x in 0..<WIDTH {
		for y in 0..<HEIGHT {
			coord := ivec2{i32(x),i32(y)}
			fcoord := vec2{f32(x), f32(y)} * CELL_SIZE
			grid[x][y].p = fcoord

			// add constraints
			offsets := [?]ivec2{
				{ 1, 0 },
				{ 1, 1 },
				{ 0, 1 },
				{ -1, 1 },
				{ 2, 0 },
				{ 2, 2 },
				{ 0, 2 },
				{ -2, 2 },
			}

			for offset in offsets {
				ocoord := coord + offset
				if ocoord.x >= WIDTH || ocoord.y >= HEIGHT || ocoord.x < 0 do continue
				ofcoord := vec2{f32(ocoord.x), f32(ocoord.y)} * CELL_SIZE

				dist := linalg.distance(fcoord, ofcoord)
				append(&constraints, Constraint{ coord, ocoord, dist, STIFFNESS})
			}
		}
	}

	append(&bulges, Bulge{ strength = DEFAULT_BULGE_STRENGTH, radius = DEFAULT_BULGE_RADIUS })

	// main loop
	for !rl.WindowShouldClose() {

		// frame stuff
		free_all(context.temp_allocator)
		dt := rl.GetFrameTime();
		_ = dt

		camera.offset = { f32(rl.GetScreenWidth()) / 2.0, f32(rl.GetScreenHeight()) / 2.0 }
		camera.target = { (WIDTH - 1) * CELL_SIZE * 0.5, (HEIGHT - 1) * CELL_SIZE * 0.5 } 
		camera.zoom = f32(rl.GetScreenWidth()) / (CELL_SIZE * WIDTH)

		rl.BeginDrawing()
		defer rl.EndDrawing()

		rl.ClearBackground(rl.BLACK)

		// contros
		if rl.IsKeyPressed(.A) { append(&bulges, Bulge{ radius = bulges[selected_bulge].radius, strength = bulges[selected_bulge].strength }); selected_bulge = len(bulges) - 1 }
		if rl.IsKeyPressed(.Q) {
			selected_bulge -= 1
			if (selected_bulge < 0) do selected_bulge = len(bulges) - 1
			pos := rl.GetWorldToScreen2D(bulges[selected_bulge].p, camera)
			rl.SetMousePosition(i32(pos.x), i32(pos.y))
		}
		if rl.IsKeyPressed(.E) {
			selected_bulge = (selected_bulge + 1) % len(bulges)
			pos := rl.GetWorldToScreen2D(bulges[selected_bulge].p, camera)
			rl.SetMousePosition(i32(pos.x), i32(pos.y))
		}
		if rl.IsKeyDown(.LEFT) do bulges[selected_bulge].radius -= dt * 3.0
		if rl.IsKeyDown(.RIGHT) do bulges[selected_bulge].radius += dt * 3.0
		if rl.IsKeyDown(.UP) do bulges[selected_bulge].strength += dt * 90.0
		if rl.IsKeyDown(.DOWN) do bulges[selected_bulge].strength -= dt * 90.0
		if rl.IsMouseButtonPressed(.LEFT) {

			smallest_dist := max(f32)
			closest_point: ivec2
			for x in 0..<WIDTH {
				for y in 0..<HEIGHT {
					p := &grid[x][y]
					dist := linalg.distance(p.p, bulges[selected_bulge].p)
					if dist < smallest_dist {
						smallest_dist = dist
						closest_point = {i32(x), i32(y)}
					}
				}
			}

		
			bulges[selected_bulge].attached = closest_point
		}

		// simulate
		for i in 0..<ITERATIONS {

			// bulge constraints
			for &bulge, i in bulges {
				p, is_attached := bulge.attached.?
					if is_attached {
						bulge.p = grid[p.x][p.y].p
					} else if i == selected_bulge {
						bulge.p = rl.GetScreenToWorld2D(rl.GetMousePosition(), camera)
					}
			}
			
			// simulate constraints
			for constraint in constraints {
				p1 := &grid[constraint.p1.x][constraint.p1.y]
				p2 := &grid[constraint.p2.x][constraint.p2.y]

				diff := p2.p - p1.p
				stretch := linalg.length(diff) - constraint.rest_len

				p1.v += STIFFNESS * stretch * linalg.normalize(diff) * dt
				p2.v -= STIFFNESS * stretch * linalg.normalize(diff) * dt
			}

			// simulate bulges
			for x in 0..<WIDTH {
				for y in 0..<HEIGHT {
					p := &grid[x][y]

					// bulge forces
					for &bulge, i in bulges {

						diff := p.p - bulge.p
						factor := math.clamp(bulge.radius - linalg.length(diff), 0.0, bulge.radius) / bulge.radius
						p.v += diff * factor * bulge.strength * dt
					}

					// edges
					if x == 0 || x == WIDTH - 1 || (x == 21 && y < 32) do p.v.x = 0
					if y == 0 || y == HEIGHT - 1 do p.v.y = 0

					// damp and apply
					p.v *= math.pow(DAMPING, dt)
					p.p += p.v * dt

					// p.p.x = math.clamp(p.p.x, 0, WIDTH * CELL_SIZE)
					// p.p.y = math.clamp(p.p.y, 0, HEIGHT * CELL_SIZE)
				}
			}
		}

		// // draw constraints
		// for constraint in constraints {
		// 	p1 := grid[constraint.p1.x][constraint.p1.y]
		// 	p2 := grid[constraint.p2.x][constraint.p2.y]

		// 	diff := p2.p - p1.p
		// 	stretch := math.abs(linalg.length(diff) - constraint.rest_len)

		// 	rl.DrawLineEx(p1.p, p2.p, 0.07, rl.ColorLerp(rl.GRAY, rl.RED, stretch * 2.0))
		// }

		// draw mesh
		{
			rl.BeginTextureMode(render)
			defer rl.EndTextureMode()

			camera.offset = { f32(render.texture.width) / 2.0, f32(render.texture.height) / 2.0 }
			camera.target = { (WIDTH - 1) * CELL_SIZE * 0.5, (HEIGHT - 1) * CELL_SIZE * 0.5 } 
			camera.zoom = f32(render.texture.width) / (CELL_SIZE * WIDTH)

			rl.ClearBackground(rl.BLACK)

			// camera
			rl.BeginMode2D(camera);
			defer rl.EndMode2D();

			rl.DrawCircleV({10, 10}, 1, rl.GRAY)
			rlgl.SetTexture(texture.id);

			// rl.BeginShaderMode(shader)
			// defer rl.EndShaderMode()
			rlgl.Begin(rlgl.QUADS)
			defer rlgl.End()

			for x in 0..<WIDTH - 1 {
				for y in 0..<HEIGHT - 1 {
					bl := grid[x][y + 1]
					br := grid[x + 1][y + 1]
					tr := grid[x + 1][y]
					tl := grid[x][y]

					bl_uv := vec2{ f32(x), f32(y + 1) } / { WIDTH * CELL_SIZE, HEIGHT * CELL_SIZE }
					br_uv := vec2{ f32(x + 1), f32(y + 1)} / { WIDTH * CELL_SIZE, HEIGHT * CELL_SIZE }
					tr_uv := vec2{ f32(x + 1), f32(y)} / { WIDTH * CELL_SIZE, HEIGHT * CELL_SIZE }
					tl_uv := vec2{ f32(x), f32(y)} / { WIDTH * CELL_SIZE, HEIGHT * CELL_SIZE }

					rlgl.TexCoord2f(bl_uv.r, bl_uv.g)
					rlgl.Vertex2f(bl.p.x, bl.p.y)
					rlgl.TexCoord2f(br_uv.r, br_uv.g)
					rlgl.Vertex2f(br.p.x, br.p.y)
					rlgl.TexCoord2f(tr_uv.r, tr_uv.g)
					rlgl.Vertex2f(tr.p.x, tr.p.y)
					rlgl.TexCoord2f(tl_uv.r, tl_uv.g)
					rlgl.Vertex2f(tl.p.x, tl.p.y)
				}
			}
		}
		
		// camera
		rl.BeginMode2D(camera);
		defer rl.EndMode2D();
		// draw particles
		for x in 0..<WIDTH {
			for y in 0..<HEIGHT {
				rl.DrawCircleV(grid[x][y].p, 0.1, rl.GRAY)
			}
		}
	}

	result := rl.LoadImageFromTexture(render.texture)
	defer rl.UnloadImage(result)
	rl.ImageFlipVertical(&result)
	rl.ExportImage(result, "out.png")
}
