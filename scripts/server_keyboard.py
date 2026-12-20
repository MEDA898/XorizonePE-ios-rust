"""Install iOS-only keyboard dismissal for the in-game server editor."""
from pathlib import Path


def install_server_keyboard(src: Path) -> None:
    path = src / 'multiplayer.rs'
    code = path.read_text()

    def once(before: str, after: str) -> None:
        nonlocal code
        if code.count(before) != 1:
            raise ValueError(f'Unexpected server editor source around {before!r}')
        code = code.replace(before, after)

    once('''            Self::Edit { address, packs, .. } => vec![''',
         '''            Self::Edit { address, packs, .. } => {
                let mut buttons = vec![''')
    once('''                    &crate::lang::get_or("gui.done", "Done"),
                    servers::parse_address(address).is_some(),
                    50,''',
         '''                    &if cfg!(target_os = "ios") {
                        crate::lang::get_or("gui.save", "Save")
                    } else {
                        crate::lang::get_or("gui.done", "Done")
                    },
                    servers::parse_address(address).is_some(),
                    50,''')
    once('''            ],
            // ConfirmScreen's two 150-wide buttons, 4 apart, under the message.''',
         '''                ];
                if cfg!(target_os = "ios") && self.focused_box((w, h)).is_some() {
                    // Keep the dismissal control above the fields, away from the OS keyboard.
                    buttons.push(b(
                        half(w) - 48.0, 29.0, 96.0,
                        &crate::lang::get_or("gui.done", "Done"), true, 61,
                    ));
                }
                buttons
            }
            // ConfirmScreen's two 150-wide buttons, 4 apart, under the message.''')
    once('''            (Self::Edit { .. } | Self::Friend { .. }, None) => {''',
         '''            (Self::Edit { focus, .. }, Some(61)) if cfg!(target_os = "ios") => {
                *focus = 2;
            }
            (Self::Edit { focus, .. }, None) if cfg!(target_os = "ios") => {
                *focus = if (half(w) - 100.0..half(w) + 100.0).contains(&x) {
                    if (66.0..86.0).contains(&y) { 0 }
                    else if (106.0..126.0).contains(&y) { 1 }
                    else { 2 }
                } else { 2 };
            }
            (Self::Edit { .. } | Self::Friend { .. }, None) => {''')
    path.write_text(code)
