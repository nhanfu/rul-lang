# a remove from the list being looped over would move the items under the loop
use io

main
    let xs = [1, 2, 3]
    for each x in xs
        remove x from xs
