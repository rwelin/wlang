// rules: build.driver.flag_order
// kind: run
// flags: --audit off --ct-steps 100000
main :: fn(sys: *System) -> int {
    audit(false, "audits are off")
    return 0
}
