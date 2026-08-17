// paste me into your raylib project!

package rlmu

import "core:fmt"
import "core:unicode/utf8"
import "core:strings"
import mu "vendor:microui"
import rl "vendor:raylib"

@(private) Color32 :: [4]u8

RLMU_State :: struct {
    atlas   : rl.Texture2D,
    ctx     : mu.Context,
}

global_state: ^RLMU_State

init :: proc() {
    global_state = new(RLMU_State)

    pixels := make([]Color32, mu.DEFAULT_ATLAS_WIDTH * mu.DEFAULT_ATLAS_HEIGHT)
    for alpha, i in mu.default_atlas_alpha do pixels[i] = {255, 255, 255, alpha}

    image := rl.Image {
        data    = raw_data(pixels),
        width   = mu.DEFAULT_ATLAS_WIDTH,
        height  = mu.DEFAULT_ATLAS_HEIGHT,
        format  = .UNCOMPRESSED_R8G8B8A8,
        mipmaps = 1,
    }

    global_state.atlas = rl.LoadTextureFromImage(image)
    delete(pixels)

    mu.init(ctx = &global_state.ctx)
    global_state.ctx.text_width  = mu.default_atlas_text_width
    global_state.ctx.text_height = mu.default_atlas_text_height
    global_state.ctx.textbox_state.set_clipboard = set_clipboard
    global_state.ctx.textbox_state.get_clipboard = get_clipboard
}

destroy :: proc() {
    rl.UnloadTexture(global_state.atlas)
    free(global_state)
    global_state = nil
}

begin :: proc() -> ^mu.Context {
    forward_text_input()
    forward_mouse_input()
    forward_keyboard_input()
    mu.begin(&global_state.ctx)
    return &global_state.ctx
}

end :: proc() {
    mu.end(&global_state.ctx)

    current_command: ^mu.Command
    for cmd_variant in mu.next_command_iterator(&global_state.ctx, &current_command) {
        #partial switch cmd in cmd_variant {
            case ^mu.Command_Text:
                draw_position := [2]i32{cmd.pos.x, cmd.pos.y}
                for char in cmd.str do if !is_utf8_continuation_byte(char) {
                    ascii := char_to_ascii(char)
                    rect  := mu.default_atlas[mu.DEFAULT_ATLAS_FONT + ascii]
                    draw_mu_atlas_texture(global_state.atlas, rect, draw_position, cmd.color)
                    draw_position.x += rect.w
                }
            case ^mu.Command_Rect:
                rl.DrawRectangle(cmd.rect.x, cmd.rect.y, cmd.rect.w, cmd.rect.h, transmute(rl.Color)cmd.color)
            case ^mu.Command_Icon:
                rect := mu.default_atlas[cmd.id]
                x := cmd.rect.x + (cmd.rect.w - rect.w) / 2
                y := cmd.rect.y + (cmd.rect.h - rect.h) / 2
                draw_mu_atlas_texture(global_state.atlas, rect, {x, y}, cmd.color)
            case ^mu.Command_Clip:
                rl.EndScissorMode()
                rl.BeginScissorMode(cmd.rect.x, cmd.rect.y, cmd.rect.w, cmd.rect.h)
        }
    }

    rl.EndScissorMode()
}

@(deferred_none=destroy)
init_scope :: proc() -> ^mu.Context { init(); return &global_state.ctx }
@(deferred_none=end)
begin_scope :: proc() -> ^mu.Context { begin(); return &global_state.ctx }

@(private)
forward_text_input :: proc() {
    text_input        : [512]byte = ---
    text_input_offset := 0

    for text_input_offset < len(text_input) {
        pressed_rune := rl.GetCharPressed()
        if pressed_rune == 0 do break
        bytes, count := utf8.encode_rune(pressed_rune)
        copy(text_input[text_input_offset:], bytes[:count])
        text_input_offset += count
    }

    mu.input_text(&global_state.ctx, string(text_input[:text_input_offset]))
}

@(private)
forward_mouse_input :: proc() {
    mouse_position := [2]i32{rl.GetMouseX(), rl.GetMouseY()}
    mouse_scroll   := rl.GetMouseWheelMove() * -30

    mu.input_mouse_move(&global_state.ctx, mouse_position.x, mouse_position.y)
    mu.input_scroll(&global_state.ctx, 0, i32(mouse_scroll))

    MouseButtonMapping :: struct {
        rl : rl.MouseButton,
        mu : mu.Mouse
    }

    @static
    MouseButtonMappings := [?]MouseButtonMapping {
        {.LEFT,   .LEFT},
        {.RIGHT,  .RIGHT},
        {.MIDDLE, .MIDDLE}
    }

    for button in MouseButtonMappings {
        if rl.IsMouseButtonPressed(button.rl) {
            mu.input_mouse_down(&global_state.ctx, mouse_position.x, mouse_position.y, button.mu)
        } else if rl.IsMouseButtonReleased(button.rl) {
            mu.input_mouse_up(&global_state.ctx, mouse_position.x, mouse_position.y, button.mu)
        }
    }
}

@(private)
forward_keyboard_input :: proc() {
    KeyMapping :: struct {
        rl : rl.KeyboardKey,
        mu : mu.Key
    }

    @static
    KeyMappings := [?]KeyMapping {
        {.LEFT_SHIFT,    .SHIFT},
        {.RIGHT_SHIFT,   .SHIFT},
        {.LEFT_CONTROL,  .CTRL},
        {.RIGHT_CONTROL, .CTRL},
        {.LEFT_ALT,      .ALT},
        {.RIGHT_ALT,     .ALT},
        {.ENTER,         .RETURN},
        {.KP_ENTER,      .RETURN},
        {.BACKSPACE,     .BACKSPACE},
        {.DELETE,        .DELETE},
        {.END,           .END},
        {.HOME,          .HOME},
        {.LEFT,          .LEFT},
        {.RIGHT,         .RIGHT},
        {.A,             .A},
        {.C,             .C},
        {.V,             .V},
        {.X,             .X},
    }

    for key in KeyMappings {
        if rl.IsKeyPressed(key.rl) {
            mu.input_key_down(&global_state.ctx, key.mu)
        } else if rl.IsKeyReleased(key.rl) {
            mu.input_key_up(&global_state.ctx, key.mu)
        }
    }
}

@(private)
draw_mu_atlas_texture :: proc(atlas: rl.Texture2D, atlas_source: mu.Rect, target_position: [2]i32, color: mu.Color) {
    rl_target_position := rl.Vector2{f32(target_position.x), f32(target_position.y)}
    rl_atlas_source := rl.Rectangle{
        f32(atlas_source.x),
        f32(atlas_source.y),
        f32(atlas_source.w),
        f32(atlas_source.h),
    }
    rl.DrawTextureRec(atlas, rl_atlas_source, rl_target_position, transmute(rl.Color)color)
}

@(private)
set_clipboard :: proc(user_data: rawptr, text: string) -> (ok: bool) {
    ctext, err := strings.clone_to_cstring(text, context.temp_allocator)
    if err == .None {
        rl.SetClipboardText(ctext)
        return true
    }
    return false
}

@(private)
get_clipboard :: proc(user_data: rawptr) -> (text: string, ok: bool) {
    ctext := rl.GetClipboardText()
    if ctext == nil || len(ctext) == 0 {
        ok = false
        return
    }
    clipboard_text, err := strings.clone_from_cstring(ctext, context.temp_allocator)
    text = clipboard_text
    ok   = err == .None
    return
}

@(private)
is_utf8_continuation_byte :: proc(char: rune) -> bool {
    return char & 0xc0 == 0x80
}

@(private)
char_to_ascii :: proc(char: rune) -> int {
    return min(int(char), 127)
}
