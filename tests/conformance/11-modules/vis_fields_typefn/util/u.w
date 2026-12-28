// the struct is created by the type function, so its declaring module is util
pub Box :: fn($T: type) -> type { return struct { pub v: T; count: int } }
