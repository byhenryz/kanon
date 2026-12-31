///|
/// Accumulate the magnitude in UInt64 to admit the asymmetric Int64 minimum.
pub fn parse_fixed(
  text : String,
  decimals : Int32,
) -> Result[Int64, KanonError] {
  let error = InvalidInput("invalid fixed-point number: " + text)
  if decimals < 0 || decimals > 4 || text.is_empty() {
    return Err(error)
  }
  let negative = text[0] == '-'
  let start = if negative || text[0] == '+' { 1 } else { 0 }
  let limit = if negative {
    9223372036854775808UL
  } else {
    9223372036854775807UL
  }
  let mut magnitude = 0UL
  let mut whole = 0
  let mut fractional = 0
  let mut dot = false
  for i in start..<text.length() {
    let ch = text[i]
    if ch == '.' && !dot && whole > 0 {
      dot = true
    } else if ch >= '0' && ch <= '9' {
      let digit = (ch.to_int() - '0'.to_int()).to_uint64()
      if magnitude > (limit - digit) / 10UL {
        return Err(error)
      }
      magnitude = magnitude * 10UL + digit
      if dot {
        fractional += 1
        if fractional > decimals {
          return Err(error)
        }
      } else {
        whole += 1
      }
    } else {
      return Err(error)
    }
  }
  if whole == 0 || (dot && fractional == 0) {
    return Err(error)
  }
  for _ in fractional..<decimals {
    if magnitude > limit / 10UL {
      return Err(error)
    }
    magnitude *= 10UL
  }
  let bits = if negative { 0UL - magnitude } else { magnitude }
  Ok(bits.reinterpret_as_int64())
}

///|
/// Format a fixed-point `Int64` scaled value with `decimals` fractional digits.
pub fn format_fixed(value : Int64, decimals : Int32) -> String {
  if decimals == 0 {
    return value.to_string()
  }
  let bits = value.reinterpret_as_uint64()
  let magnitude = if value < 0L { 0UL - bits } else { bits }
  let digits = magnitude.to_string()
  let sign = if value < 0L { "-" } else { "" }
  let split = digits.length() - decimals
  if split <= 0 {
    let zeros = String::repeat("0", -split)
    sign + "0." + zeros + digits
  } else {
    sign + digits[:split].to_owned() + "." + digits[split:].to_owned()
  }
}

///|
/// Unsigned subtraction is exact for ordered signed endpoints.
pub fn span(lo : Int64, hi : Int64) -> UInt64 {
  hi.reinterpret_as_uint64() - lo.reinterpret_as_uint64()
}
