// The interpreter (with folding disabled) must agree with the checker's
// constant folder on every constant below.
A :: 7
B :: A * 6 - 1
C :: -B / 4
D :: -B % 4
E :: B << 3 | 5
F :: (B ^ 0x55) & 0xFF
G :: ~A
H: u8 : 250 +% 10
I: u8 : 3 -% 5
J: i16 : -32768 *% -1
K: u32 : 0xFFFF_FFFF >> 7
L: i32 : -100 >> 3
M :: 9223372036854775807 / 3
N: u64 : 18446744073709551615 / 7
O :: cast(u8, 200) + cast(u8, 55)
P :: cast(f64, 7) / 2.0
Q :: 0.1 + 0.2
R: f32 : 0.1
S :: cast(int, 3.99)
T :: cast(int, -3.99)
U :: truncate(u8, 0x1234)
X :: min(3, -4) + max(10, 2) + abs(-6)
Y :: 1 < 2 && 2 <= 2 || false
Z :: !(3 == 4) && 5 != 6
S1 :: "héllo"
S2 :: len(S1)
S4 :: S1 == "héllo"
Color :: enum { red; green = 5; blue }
C1 :: Color.blue
C2 :: cast(int, Color.blue)
C3 :: cast(Color, 5)
Pt :: struct { x: int; y: int }
P1 :: Pt.{ x = 3, y = -4 }
P2 :: P1.x * P1.y
Arr :: [4]int.{ 1, 2, 3, 4 }
A1 :: Arr[2] + Arr[3]
R1 :: 'é'
R2 :: cast(rune, 0x1F600)
F1 :: cast(f32, 16777217)
F2 :: cast(f64, 9007199254740993)
F3 :: cast(f32, 1.0e40)
F4 :: -0.0
I8 :: cast(i8, -128) / cast(i8, 3)
U64 :: cast(u64, 1) << 63
SH :: -1 >> 63
