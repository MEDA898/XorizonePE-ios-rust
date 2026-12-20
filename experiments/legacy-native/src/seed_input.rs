//! Java 1.12.2 seed-field conversion. Keeps text exactly as entered.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SeedInput { Random, Exact(i64) }

pub fn interpret_seed(input: &str) -> SeedInput {
    if input.is_empty() { return SeedInput::Random; }
    match parse_java_long(input) {
        Some(0) => SeedInput::Random,
        Some(n) => SeedInput::Exact(n),
        None => SeedInput::Exact(i64::from(input.encode_utf16().fold(0_i32, |h, u| {
            h.wrapping_mul(31).wrapping_add(i32::from(u))
        }))),
    }
}

fn parse_java_long(input: &str) -> Option<i64> {
    let (negative, digits) = if let Some(s) = input.strip_prefix('-') { (true, s) }
        else if let Some(s) = input.strip_prefix('+') { (false, s) }
        else { (false, input) };
    if digits.is_empty() { return None; }
    let mut value = 0_i64;
    for unit in digits.encode_utf16() {
        value = value.checked_mul(10)?.checked_sub(i64::from(decimal_digit(unit)?))?;
    }
    if negative { Some(value) } else { value.checked_neg() }
}

fn decimal_digit(unit: u16) -> Option<u16> {
    // BMP decimal digit blocks in Unicode 6.2 (Java 8 Character).
    const ZERO: &[u16] = &[
        0x0030, 0x0660, 0x06F0, 0x07C0, 0x0966, 0x09E6, 0x0A66, 0x0AE6,
        0x0B66, 0x0BE6, 0x0C66, 0x0CE6, 0x0D66, 0x0E50, 0x0ED0, 0x0F20,
        0x1040, 0x1090, 0x17E0, 0x1810, 0x1946, 0x19D0, 0x1A80, 0x1A90,
        0x1B50, 0x1BB0, 0x1C40, 0x1C50, 0xA620, 0xA8D0, 0xA900, 0xA9D0,
        0xAA50, 0xABF0, 0xFF10,
    ];
    ZERO.iter().find_map(|&base| unit.checked_sub(base).filter(|&n| n < 10))
}

#[cfg(test)]
mod tests {
    use super::{interpret_seed, SeedInput::*};
    #[test]
    fn java_112_field_semantics() {
        for (text, expected) in [
            ("", Random), ("0", Random), ("-0", Random), ("+００", Random),
            ("+42", Exact(42)), ("-0042", Exact(-42)), ("١۲３", Exact(123)),
            ("9223372036854775807", Exact(i64::MAX)),
            ("-9223372036854775808", Exact(i64::MIN)),
            ("9223372036854775808", Exact(-1773151197)),
            (" 42", Exact(32414)), ("42 ", Exact(51554)), (" ", Exact(32)), ("-", Exact(45)),
            ("😀", Exact(1772899)), ("𐒡", Exact(1770688)),
            ("polygenelubricants", Exact(-2147483648)), ("\0", Exact(0)),
        ] { assert_eq!(interpret_seed(text), expected, "{text:?}"); }
    }
}
