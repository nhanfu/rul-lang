# the server releases the texts of a request, so an action may not keep a new one
type Note = record
    title: text
    seen: int

action rename(n: Note)
    changes n.title
    set n.title = "new"

endpoint POST /notes/{note}/rename runs rename(note)
