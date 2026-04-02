package main

import "core:fmt"
import rl "vendor:raylib"
import "core:math"
import "core:math/linalg"

camera: rl.Camera2D

CELL_SIZE :: 1.0
WIDTH :: 40
HEIGHT :: 24

vec2 :: [2]f32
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
}
bulges: [dynamic]Bulge
selected_bulge: int

ITERATIONS :: 10

DAMPING :: 0.01
STIFFNESS :: 220.0

DEFAULT_BULGE_RADIUS :: 8.0
DEFAULT_BULGE_STRENGTH :: 500.0

main :: proc() {
	
	// init raylib
    rl.SetConfigFlags({.WINDOW_UNDECORATED, .WINDOW_RESIZABLE, .MSAA_4X_HINT}); 
	rl.InitWindow(1280, 720, "Constraints")
	defer rl.CloseWindow()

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

		// camera
		rl.BeginMode2D(camera);
		defer rl.EndMode2D();

		// contros
		if rl.IsKeyPressed(.A) { append(&bulges, bulges[selected_bulge]); selected_bulge = len(bulges) - 1 }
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

		// simulate
		for i in 0..<ITERATIONS {

			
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
						
						if i == selected_bulge {
							bulge.p = rl.GetScreenToWorld2D(rl.GetMousePosition(), camera)
						}

						diff := p.p - bulge.p
						factor := math.clamp(bulge.radius - linalg.length(diff), 0.0, bulge.radius) / bulge.radius
						p.v += diff * factor * bulge.strength * dt
					}

					// edges
					if x == 0 || x == WIDTH - 1 do p.v.x = 0
					if y == 0 || y == HEIGHT - 1 do p.v.y = 0

					// damp and apply
					p.v *= math.pow(DAMPING, dt)
					p.p += p.v * dt

					// p.p.x = math.clamp(p.p.x, 0, WIDTH * CELL_SIZE)
					// p.p.y = math.clamp(p.p.y, 0, HEIGHT * CELL_SIZE)
				}
			}
		}
		
		// draw particles
		for x in 0..<WIDTH {
			for y in 0..<HEIGHT {
				rl.DrawCircleV(grid[x][y].p, 0.1, rl.GRAY)
			}
		}

		for constraint in constraints {
			p1 := grid[constraint.p1.x][constraint.p1.y]
			p2 := grid[constraint.p2.x][constraint.p2.y]

			diff := p2.p - p1.p
			stretch := math.abs(linalg.length(diff) - constraint.rest_len)

			rl.DrawLineEx(p1.p, p2.p, 0.07, rl.ColorLerp(rl.GRAY, rl.RED, stretch * 2.0))
		}
	}
}
