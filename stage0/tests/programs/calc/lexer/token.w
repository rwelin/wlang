pub Kind :: enum u8 { number; plus; minus; star }

pub Token :: struct {
    pub kind:  Kind
    pub value: i64
}
