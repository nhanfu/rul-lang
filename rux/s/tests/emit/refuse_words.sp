use io
use strings

function count_words(path: text) -> map of text to int
    tune "the file may be several GB, do not load it all into memory"
    let counts = map of text to int
    for each line in io.lines(path)
        for each word in strings.split(line, " ")
            increase counts[word] by 1
    return counts
