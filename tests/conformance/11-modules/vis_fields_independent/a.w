util :: import "util"
// P is pub, but its field hidden is not: a non-empty literal is an error
p :: util.P.{ shown = 1 }
