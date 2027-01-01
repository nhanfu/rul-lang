# a record with a map field cannot be the item of a list: a list of records is one array per field
use io
type Bag = record
    m: map of int to int
    n: int
main
    let b = list of Bag
    io.print("x")
