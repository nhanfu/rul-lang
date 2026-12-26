import corpus

CASES = """
"""

ACCEPTED = """
"""


def table(text):
    for line in text.strip().split("\n"):
        if line:
            yield line


def cases():
    for number, line in enumerate(table(CASES), 1):
        rule, verdict, name, text = line.split(" | ", 3)
        yield "%03d %s" % (number, name), rule, verdict, corpus.expand([text])


def accepted():
    for number, line in enumerate(table(ACCEPTED), 1):
        name, text = line.split(" | ", 1)
        yield "%03d %s" % (number, name), corpus.expand([text])
