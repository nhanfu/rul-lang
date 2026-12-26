FAR = 40
LARGE = 10 ** 6


class NoValue(Exception):
    pass


def parse_lin(words):
    terms, constant = {}, 0
    for word in words:
        if "*" in word:
            factor, name = word.split("*", 1)
            terms[name] = terms.get(name, 0) + int(factor)
        else:
            constant = int(word)
    return terms, constant


def lin_text(terms, constant=0):
    words = ["%d*%s" % (terms[name], name) for name in sorted(terms) if terms[name]]
    if constant or not words:
        words.append(str(constant))
    return " ".join(words)


class Text:
    def __init__(self, text):
        self.functions = {}
        self.apps = {}
        self.monos = {}
        self.cells = {}
        self.sums = {}
        self.stores = {}
        self.claims = []
        claim = None
        for line in text.split("\n"):
            words = line.split(" ")
            kind = words[0]
            if kind == "spec":
                self.functions[words[1]] = tuple(int(word) for word in words[2:7])
            elif kind == "app":
                self.apps[words[1]] = (words[2], parse_lin(words[3:]))
            elif kind == "mono":
                self.monos[words[1]] = (words[2], words[3])
            elif kind == "cell":
                self.cells[words[1]] = (words[2], int(words[3]), parse_lin(words[4:]))
            elif kind == "rapp":
                self.sums[words[1]] = (words[2], int(words[3]), int(words[4]))
            elif kind == "store":
                index = parse_lin([words[4]] if words[4].isdigit() else ["1*" + words[4]])
                self.stores[words[1], int(words[3])] = (index, parse_lin(words[5:]))
            elif kind == "obligation":
                claim = {"hyps": [], "goal": None, "rule": None}
                self.claims.append(claim)
            elif kind == "hyp":
                claim["hyps"].append(parse_lin(words[2:]))
            elif kind == "goal":
                claim["goal"] = parse_lin(words[1:])
            elif kind == "rule":
                claim["rule"] = words[1:]
        for claim in self.claims:
            claim["facts"] = claim["hyps"] + self.domain(claim["rule"])

    def domain(self, rule):
        if rule[0] == "R3":
            return [({rule[1]: 1}, 0)]
        if rule[0] == "R4":
            terms, constant = parse_lin(rule[2:-1])
            below = dict(terms)
            below[rule[1]] = below.get(rule[1], 0) - 1
            return [({rule[1]: 1}, 0), (below, constant - 1)]
        return []


class World:
    def __init__(self, text, random):
        self.text = text
        self.random = random
        self.free = {}
        self.memory = {}
        self.outside = {}
        self.known = {}

    def set(self, name, value):
        if abs(value) > LARGE:
            raise NoValue()
        self.free[name] = value
        self.known = {}

    def name(self, name):
        if name not in self.known:
            self.known[name] = self.compute(name)
        return self.known[name]

    def compute(self, name):
        text = self.text
        if name in text.monos:
            left, right = text.monos[name]
            return self.name(left) * self.name(right)
        if name in text.apps:
            function, argument = text.apps[name]
            return self.function(function, self.lin(argument))
        if name in text.cells:
            region, version, index = text.cells[name]
            return self.read(region, version, self.lin(index))
        if name in text.sums:
            region, version, count = text.sums[name]
            return sum(self.read(region, version, index) for index in range(count))
        if name not in self.free:
            self.free[name] = self.random.randint(-3, 6)
        return self.free[name]

    def function(self, name, argument):
        if name not in self.text.functions or argument > FAR:
            raise NoValue()
        if argument < 0:
            return self.outside.setdefault((name, argument), self.random.randint(-3, 6))
        first, second, constant, before, value = self.text.functions[name]
        for step in range(argument):
            before, value = value, first * value + second * before + constant
        return before

    def read(self, region, version, index):
        while (region, version) in self.text.stores:
            place, value = self.text.stores[region, version]
            if self.lin(place) == index:
                return self.lin(value)
            version -= 1
        key = region, version, index
        return self.memory.setdefault(key, self.random.randint(-3, 6))

    def lin(self, value):
        return sum(factor * self.name(name) for name, factor in value[0].items()) + value[1]

    def roots(self, value):
        found = []
        todo = list(value[0])
        seen = set()
        while todo:
            name = todo.pop()
            if name in seen:
                continue
            seen.add(name)
            text = self.text
            if name in text.monos:
                todo += text.monos[name]
            elif name in text.apps:
                todo += text.apps[name][1][0]
            elif name in text.cells:
                region, version, index = text.cells[name]
                todo += index[0]
                while (region, version) in text.stores:
                    place, stored = text.stores[region, version]
                    todo += list(place[0]) + list(stored[0])
                    version -= 1
            elif name not in text.sums:
                found.append(name)
        return sorted(found)


def false_at(text, claim, random, tries=12, steps=25):
    goal = claim["goal"]
    wanted = claim["facts"] + [({name: -factor for name, factor in goal[0].items()}, -goal[1] - 1)]
    for attempt in range(tries):
        world = World(text, random)
        try:
            for step in range(steps):
                broken = [value for value in wanted if world.lin(value) < 0]
                if not broken:
                    return world.free
                value = random.choice(broken)
                roots = world.roots(value)
                if not roots:
                    world.memory.clear()
                    world.known = {}
                    continue
                name = random.choice(roots)
                factor = value[0].get(name, 0)
                if factor and random.random() < 0.8:
                    distance = -world.lin(value)
                    move = (distance + abs(factor) - 1) // abs(factor)
                    world.set(name, world.free.get(name, 0) + (move if factor > 0 else -move))
                else:
                    world.set(name, world.free.get(name, 0) + random.randint(-3, 3))
        except NoValue:
            continue
    return None


def counterexample(source, random):
    try:
        text = Text(source)
        for number, claim in enumerate(text.claims, 1):
            values = false_at(text, claim, random)
            if values is not None:
                return number, claim["rule"][0], values
    except (ValueError, IndexError, KeyError, TypeError, AttributeError, RecursionError):
        return None
    return None
