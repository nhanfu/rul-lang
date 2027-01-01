# a line of the app layer the trial server does not serve is refused, not dropped
action touch(n: Note)
    changes n.seen

every endpoint
    with log.all()

endpoint POST /notes/{note}/touch runs touch(note)
