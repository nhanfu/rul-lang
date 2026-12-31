action put(shelf: map of text to int, title: text)
    changes shelf
    set shelf[title] = 1
    require title != ""
