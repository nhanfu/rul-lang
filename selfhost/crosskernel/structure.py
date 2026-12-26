import corpus
import test_extension

MACROS = {
    "@SPEC": "spec f 1 1 0 0 1 ; src f 1 1 0 0 1",
    "@TWO": "spec f 1 1 0 0 1 ; spec g 1 1 0 0 1 ; src f 1 1 0 0 1 ; src g 1 1 0 0 1",
    "@TRUE": "obligation 1 ; goal 0 ; rule R1 1",
    "@STEP": "app x2 f 1*v 2 ; app x1 f 1*v 1 ; app x0 f 1*v",
    "@PAIR": "spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; app a0 f 0 ; app a1 f 1 ; app x0 f 1*v ; app x1 f 1*v 1 ; app x2 f 1*v 2",
    "@BASE": "obligation 1 ; goal 1*a0 ; rule R9 a0 1 0 1 ; obligation 2 ; goal 1*a1 ; rule R9 a1 1 0 1",
    "@NEXT": "obligation 3 ; hyp guard 1*x0 ; hyp guard 1*x1 ; hyp guard 1*v ; goal 1*x1 ; rule R1 0 1 0 1",
    "@LAST": "obligation 4 ; hyp guard 1*x0 ; hyp guard 1*x1 ; hyp guard 1*v ; goal 1*x2 ; rule R9 x2 x1 x0 1 1 0 1 0 1",
    "@BOUND": "obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal -1*v 2 ; rule R1 0 1 1 ; obligation 2 ; goal -1*v 2 ; rule R4 v 3 1",
    "@SAME": "mono mono$1$a$b a b ; mono mono$1$b$a b a ; obligation 1 ; hyp req 16777216*mono$1$a$b 1*mono$1$b$a ; "
             "goal 16777216*mono$1$a$b 1*mono$1$b$a ; rule R1 1 1",
}


def recurrence(inner, declaration, instance):
    shift = "1*%s 1*v" % inner
    result = [declaration, "app x2 f %s 2 ; app x1 f %s 1 ; app x0 f %s" % (shift, shift, shift)]
    if instance:
        shift = "1*m 1*%s" % inner if "m" < inner else "1*%s 1*m" % inner
        result.append("app y2 f %s 2 ; app y1 f %s 1 ; app y0 f %s" % (shift, shift, shift))
    fact = "hyp guard 1*%s ; " % inner
    goal = "goal -1*x0 -1*x1 1*x2"
    result += [
        "obligation 1 ; %shyp guard 1*v ; hyp guard -1*v 2 ; hyp guard 1*%s 1*v ; %s ; rule R9 x2 x1 x0 0 0 0 0 1 0 1" % (fact, inner, goal),
        "obligation 2 ; %shyp guard 1*v ; hyp guard -1*v 2 ; hyp guard -1*%s -1*v -1 ; %s ; rule R1 1 1 0 1 0" % (fact, inner, goal),
        "obligation 3 ; %shyp guard 1*v ; hyp guard -1*v 2 ; %s ; rule R5 1*%s 1*v 1 2" % (fact, goal, inner),
        "obligation 4 ; %s%s ; rule R4 v 3 3" % (fact, goal),
        "obligation 5 ; %shyp guard 1*m ; hyp guard -1*m 2 ; goal -1*y0 -1*y1 1*y2 ; rule R11 v 4 1*m" % fact]
    return " ; ".join(result)


def nested():
    square = "mono$1$v$v"
    goal = "goal -1*x0 -1*x1 1*x2"
    return " ; ".join([
        "spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; app x2 f 1*%s 2 ; app x1 f 1*%s 1 ; app x0 f 1*%s" % (square, square, square),
        "mono %s v v" % square,
        "obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; hyp guard 1*%s ; %s ; rule R9 x2 x1 x0 0 0 0 1 0 1" % (square, goal),
        "obligation 2 ; hyp guard 1*v ; hyp guard -1*v 2 ; hyp guard -1*%s -1 ; %s ; rule R16 1 1 0 0 1 0 1" % (square, goal),
        "obligation 3 ; hyp guard 1*v ; hyp guard -1*v 2 ; %s ; rule R5 1*%s 1 2" % (goal, square),
        "obligation 4 ; %s ; rule R4 v 3 3" % goal,
        "obligation 5 ; hyp guard 1*m ; hyp guard -1*m 2 ; %s ; rule R11 v 4 1*m" % goal])


def power(count):
    name, text = "a", []
    for step in range(count - 1):
        pair = name, "a"
        name = "mono$%d$%s$%s" % (len(name), *pair)
        text.append("mono %s %s %s" % (name, *pair))
    return " ; ".join(text + ["obligation 1 ; hyp req 1*%s ; goal 1*%s ; rule R1 1 1" % (name, name),
                              "cost f 0 a | 1*%s 1 ; part 1 one ; total 1 1" % name])


def products(left, right):
    names = ["a%d" % n for n in range(left)], ["b%d" % n for n in range(right)]
    forms = [" ".join("1*" + name for name in group) for group in names]
    goal = "1*mono$1$p$q -1*mono$1$r$s"
    return " ; ".join([
        "mono mono$1$p$q p q ; mono mono$1$r$s r s ; obligation 1 ; hyp req %s ; goal %s ; rule R1 1 1" % (goal, goal),
        "obligation 2 ; goal 0 ; rule R1 1 ; obligation 3 ; goal 1 ; rule R1 1",
        "cost g 0 p q r s | %s 1 ; part 1 one ; total 1 1" % goal,
        "cost f 0 %s | 1 ; part 1 call g 2 3 | %s | %s | %s | %s | 1 ; total 1 2" % (" ".join(names[0] + names[1]), *forms, *forms)])


def chain(name, count):
    parts = ["part 1 zero"]
    for number in range(2, count + 1):
        parts.append("part %d zero" % number if number % 2 == 0 else "part %d seq %d %d" % (number, number - 2, number - 1))
    return " ; ".join(["cost %s 0 | 0" % name] + parts + ["total %d 1" % count])


CASES = """
text | malformed | an integer with a plus | obligation 1 ; goal +1 ; rule R1 1
text | malformed | a certificate number with a leading zero | obligation 1 ; goal 0 ; rule R1 01
text | malformed | minus zero | obligation 1 ; goal -0 ; rule R1 1
text | limit | a number above the limit | obligation 1 ; goal 16777217 ; rule R1 1
text | limit | a number below the limit | obligation 1 ; hyp guard -16777217 ; goal 0 ; rule R1 1 1
text | malformed | a name with a dot | obligation 1 ; hyp guard 1*a.b ; goal 1*a.b ; rule R1 1 1
text | malformed | a hyp without a linear form | obligation 1 ; hyp guard ; goal 0 ; rule R1 0 1
text | malformed | a factor zero | obligation 1 ; goal 0*a ; rule R1 1
text | malformed | a constant zero after a name | obligation 1 ; hyp guard 1*a 0 ; goal 1*a ; rule R1 1 1
text | malformed | names out of order | obligation 1 ; hyp guard 1*b 1*a ; goal 1*a 1*b ; rule R1 1 1
text | malformed | a name twice | obligation 1 ; hyp guard 1*a 1*a ; goal 2*a ; rule R1 1 1
text | malformed | two constants | obligation 1 ; goal 5 5 ; rule R1 1
text | malformed | a space at the end of a linear form | obligation 1 ; goal 0  ; rule R1 1
text | malformed | an unknown line | foo a ; @TRUE
text | malformed | a declaration after an obligation | @TRUE ; mono mono$1$a$b a b
text | malformed | an unknown rule | obligation 1 ; goal 0 ; rule R6 1
text | malformed | the first obligation has the number 2 | obligation 2 ; goal 0 ; rule R1 1
text | malformed | a pair line before R1 | obligation 1 ; goal 0 ; pair 0 ; rule R1 1
declaration | malformed | a spec line without src before an obligation | spec f 1 1 0 0 1 ; obligation 1 ; goal 99999999 ; rule R1 1
declaration | malformed | a spec line without src before a product | spec f 1 1 0 0 1 ; mono mono$1$a$b a b ; src f 1 1 0 0 1
declaration | malformed | a spec line without src at the end | spec f 1 1 0 0 1
declaration | malformed | a spec line with four numbers | spec f 1 1 0 0 ; src f 1 1 0 0
declaration | malformed | a spec line after a src line | spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; spec g 1 1 0 0 1 ; src g 1 1 0 0 1
declaration | malformed | a function twice | spec f 1 1 0 0 1 ; spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; src f 1 1 0 0 1
declaration | malformed | a src line without spec | src f 1 1 0 0 1 ; src f 1 1 0 0 99999999
declaration | malformed | src with another number | spec f 1 1 0 0 1 ; src f 1 1 0 0 2
declaration | malformed | src lines in another order | spec f 1 1 0 0 1 ; spec g 1 1 0 0 1 ; src g 1 1 0 0 1 ; src f 1 1 0 0 1
declaration | malformed | an app line of one word | @SPEC ; app a
declaration | malformed | an app of an unknown function | app a g 0
declaration | malformed | an app name twice | @SPEC ; app a f 0 ; app a f 1
declaration | malformed | a mono line with four names | mono mono$1$a$b a b c
declaration | malformed | a mono line with another pair | mono mono$1$a$b a c
declaration | malformed | a mono line twice | mono mono$1$a$b a b ; mono mono$1$a$b a b
declaration | malformed | a cell line of one word | cell a
declaration | malformed | a cell line after a store line | store r 0 1 0 0 ; cell a r 0 0
declaration | malformed | a cell name twice | cell a r 0 0 ; cell a r 0 1
declaration | malformed | a rapp line with five words | rapp s r 0 1 1
declaration | malformed | a rapp with 17 elements | rapp s r 0 17
declaration | malformed | a rapp name twice | rapp s r 0 1 ; rapp s r 0 2
declaration | malformed | a store line of one word | store r
declaration | malformed | a store that skips a version | store r 0 2 0 0
declaration | malformed | two stores of one version | store r 0 1 0 0 ; store r 0 1 1 0
declaration | malformed | a store at a negative index | store r 0 1 -1 0
declaration | malformed | one name for a cell and a rapp | cell a r 0 0 ; rapp a r 0 1
declaration | malformed | one name for an app and a cell | @SPEC ; app a f 0 ; cell a r 0 0
declaration | malformed | an app of itself | @SPEC ; app a f 1*a
declaration | malformed | a cell that its own store uses | cell n bal 1 1*i ; store bal 0 1 i 1*n 1
declaration | malformed | a store index that is the cell after it | cell n bal 1 1*i ; store bal 0 1 n 5
declaration | malformed | a rapp that its own store uses | rapp s bal 1 2 ; store bal 0 1 i 1*s
declaration | malformed | a circle through two stores | cell n bal 2 1*i ; store bal 0 1 i 1*n ; store bal 1 2 j 5
R1 | refused | one number is missing | obligation 1 ; hyp guard -1 ; goal 5 ; rule R1 1
R1 | refused | no numbers | obligation 1 ; goal 0 ; rule R1
R1 | malformed | a negative certificate number | obligation 1 ; hyp guard 1*a ; goal -1*a -1 ; rule R1 -1 1
R2 | malformed | five words | obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard 0 ; goal 0 ; rule R2 1 1 0 1 1
R2 | refused | the first hyp number is 0 | @TRUE ; obligation 2 ; hyp guard 1*a ; hyp guard -1*a ; goal 0 ; rule R2 0 1 0 1
R2 | refused | the second hyp number is 0 | @TRUE ; obligation 2 ; hyp guard 1*a ; hyp guard -1*a ; goal 0 ; rule R2 1 0 0 1
R2 | refused | the first hyp number is too high | @TRUE ; obligation 2 ; hyp guard 1*a ; hyp guard -1*a ; goal 0 ; rule R2 3 1 0 1
R2 | refused | the second hyp number is too high | @TRUE ; obligation 2 ; hyp guard 1*a ; hyp guard -1*a ; goal 0 ; rule R2 1 3 0 1
R2 | refused | the hyps are not opposite | @TRUE ; obligation 2 ; hyp guard 1*a ; hyp guard 1*a ; goal -1*a ; rule R2 1 2 -1 1
R2 | refused | the body is the obligation itself | obligation 1 ; hyp guard 0 ; goal -1 ; rule R2 1 1 0 1
R2 | refused | the body is a later obligation | obligation 1 ; hyp guard 0 ; goal 0 ; rule R2 1 1 0 2 ; obligation 2 ; goal 0 ; rule R1 1
R2 | refused | the body does not exist | obligation 1 ; hyp guard 0 ; goal 0 ; rule R2 1 1 0 7
R2 | refused | the body has the number 0 | obligation 1 ; hyp guard 0 ; goal 0 ; rule R2 1 1 0 0
R2 | refused | the body is refused | obligation 1 ; goal -1 ; rule R1 1 ; obligation 2 ; hyp guard 0 ; goal -1 ; rule R2 1 1 0 1
R2 | refused | the body has rule R4 | @BOUND ; obligation 3 ; hyp guard 0 ; goal -1*v 2 ; rule R2 1 1 0 2
R2 | refused | the body has rule R3 | obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard 1*v ; goal 1*v 1 ; rule R1 1 1 ; obligation 3 ; goal 1*v ; rule R3 v 1 2 ; obligation 4 ; hyp guard 0 ; goal 1*v ; rule R2 1 1 0 3
R2 | refused | a product of the image is not declared | mono mono$1$i$k i k ; obligation 1 ; hyp guard 1*c ; goal 1*c ; rule R1 1 1 ; obligation 2 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; hyp guard 1*c 1*mono$1$i$k ; goal 1*c ; rule R2 1 2 0 1
R3 | malformed | four words without a pair line | obligation 1 ; goal 0 ; rule R3 v 1 1 1 1
R3 | malformed | three words with a pair line | obligation 1 ; goal 0 ; pair 0 ; rule R3 v 1 1
R3 | refused | the base has a hyp of its own | obligation 1 ; hyp guard -1 ; goal -1 ; rule R1 1 0 ; obligation 2 ; hyp guard -1 ; hyp guard 1*v ; goal -1 ; rule R1 1 0 0 ; obligation 3 ; goal -1 ; rule R3 v 1 2
R3 | refused | the goal has the square of the variable | mono mono$1$v$v v v ; obligation 1 ; goal 1*mono$1$v$v ; rule R13 0 1*v ; obligation 2 ; hyp guard 1*mono$1$v$v ; hyp guard 1*v ; goal 1*mono$1$v$v ; rule R13 0 1*v ; obligation 3 ; goal 1*mono$1$v$v ; rule R3 v 1 2
R3 | refused | the base proves another goal | obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard -1 ; hyp guard 1*v ; goal -1 ; rule R1 1 0 1 ; obligation 3 ; goal -1 ; rule R3 v 1 2
R3 | refused | the step proves another goal | obligation 1 ; goal 1 ; rule R1 1 ; obligation 2 ; hyp guard -1*v 1 ; hyp guard 1*v ; goal 0 ; rule R1 0 0 1 ; obligation 3 ; goal -1*v 1 ; rule R3 v 1 2
R3 | refused | the step has no induction hypothesis | obligation 1 ; goal 1 ; rule R1 1 ; obligation 2 ; hyp guard 1*v ; goal 1*v 2 ; rule R1 1 1 ; obligation 3 ; goal 1*v 1 ; rule R3 v 1 2
R3 | refused | the variable is a declared name | cell v r 0 0 ; obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard 1*v ; goal 1*v 1 ; rule R1 1 1 ; obligation 3 ; goal 1*v ; rule R3 v 1 2
R3 | refused | the pair form over a declared name | cell v r 0 0 ; obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard 1*v ; hyp guard 0 ; goal 1*v 1 ; rule R1 1 0 1 ; obligation 3 ; hyp guard 1*v ; hyp guard 0 ; goal 0 ; rule R1 0 0 1 ; obligation 4 ; goal 1*v ; pair 0 ; rule R3 v 1 2 1 3
R3-pair | refused | the partner has another base | @PAIR ; @BASE ; @NEXT ; @LAST ; obligation 5 ; goal 1*x0 ; pair 1*x1 ; rule R3 v 1 3 1 4
R3-pair | refused | the partner has another step | @PAIR ; @BASE ; @NEXT ; @LAST ; obligation 5 ; goal 1*x0 ; pair 1*x1 ; rule R3 v 1 3 2 3
R3-pair | refused | the square of the variable | mono mono$1$v$v v v ; obligation 1 ; goal 1*mono$1$v$v ; rule R13 0 1*v ; obligation 2 ; goal 0 ; rule R1 1 ; obligation 3 ; hyp guard 1*mono$1$v$v ; hyp guard 1*v ; hyp guard 0 ; goal 1*mono$1$v$v ; rule R13 0 1*v ; obligation 4 ; hyp guard 1*mono$1$v$v ; hyp guard 1*v ; hyp guard 0 ; goal 0 ; rule R1 0 0 0 1 ; obligation 5 ; goal 1*mono$1$v$v ; pair 0 ; rule R3 v 1 3 2 4
R4 | malformed | no words | obligation 1 ; goal 0 ; rule R4
R4 | malformed | no bound | obligation 1 ; goal 0 ; rule R4 v 1
R4 | refused | the bound has the variable | obligation 1 ; hyp guard 1*v ; goal 1*v ; rule R1 1 1 ; obligation 2 ; goal 1*v ; rule R4 v 2*v 1 1
R4 | refused | the bound is an app of the variable | @SPEC ; app b f 1*v ; obligation 1 ; hyp guard 1*v ; hyp guard 1*b -1*v -1 ; goal 1*b -1*v -1 ; rule R1 0 1 1 ; obligation 2 ; goal 1*b -1*v -1 ; rule R4 v 1*b 1
R4 | refused | a hyp is a cell at the variable | cell c r 0 1*v ; obligation 1 ; hyp guard 1*c ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*c ; rule R1 1 0 0 1 ; obligation 2 ; hyp guard 1*c ; goal 1*c ; rule R4 v 3 1
R5 | malformed | no form | obligation 1 ; goal 0 ; rule R5 1 1
R5 | refused | the second case is another one | obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R1 1 1 ; obligation 2 ; hyp guard 1*x ; goal 1*x ; rule R5 1*x 1 1 ; obligation 3 ; goal 1*x ; rule R5 1*x 1 1
R9-base | malformed | four names | @SPEC ; app a f 0 ; obligation 1 ; goal 0 ; rule R9 a a a a 1
R9-base | malformed | no name | obligation 1 ; goal 0 ; rule R9 1
R9-base | refused | the name is not an app | obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R9 x 1 1
R9-base | refused | the app is not in the goal | @SPEC ; app a f 0 ; obligation 1 ; hyp guard 1*w ; goal 1*w ; rule R9 a 1 1
R9-base | refused | the argument is not constant | spec f 1 1 0 0 -1 ; src f 1 1 0 0 -1 ; app p f 1*i ; obligation 1 ; goal 1*p ; rule R9 p 1 0 1
R9-base | refused | the argument is negative | @SPEC ; app p f -1 ; obligation 1 ; goal 1*p ; rule R9 p 1 0 1
R9-base | refused | the argument is 1025 | spec f 0 0 5 1 1 ; src f 0 0 5 1 1 ; app a f 1025 ; obligation 1 ; goal 1*a -5 ; rule R9 a 1 0 1
R9-base | refused | the value is above the limit | @SPEC ; app a f 37 ; obligation 1 ; goal 1*a ; rule R9 a 1 0 1
R9-equal | malformed | one hyp number | @SPEC ; app a f 0 ; obligation 1 ; goal 0 ; rule R9 a a 1
R9-equal | refused | two functions | spec f 1 1 0 0 1 ; spec g 1 1 0 5 1 ; src f 1 1 0 0 1 ; src g 1 1 0 5 1 ; app p f 1*i ; app q g 1*i ; obligation 1 ; hyp guard 0 ; goal 1*p -1*q ; rule R9 p q 1 1 0 1 0 1
R9-equal | refused | the first hyp number is 0 | @SPEC ; app p f 1*i ; app q f 1*j ; obligation 1 ; hyp guard -1*i 1*j ; hyp guard 1*i -1*j ; goal 1*p -1*q ; rule R9 p q 0 1 0 0 1 0 1
R9-equal | refused | the second hyp number is 0 | @SPEC ; app p f 1*i ; app q f 1*j ; obligation 1 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; goal 1*p -1*q ; rule R9 p q 1 0 0 0 1 0 1
R9-equal | refused | the first hyp number is too high | @SPEC ; app p f 1*i ; app q f 1*j ; obligation 1 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; goal 1*p -1*q ; rule R9 p q 3 1 0 0 1 0 1
R9-equal | refused | the second hyp number is too high | @SPEC ; app p f 1*i ; app q f 1*j ; obligation 1 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; goal 1*p -1*q ; rule R9 p q 1 3 0 0 1 0 1
R9-equal | refused | only one direction of the equality | @SPEC ; app p f 1*i ; app q f 1*j ; obligation 1 ; hyp guard 1*i -1*j ; hyp guard 1*i -1*j ; goal 1*p -1*q ; rule R9 p q 1 2 0 0 1 0 1
R9-step | refused | two functions | @TWO ; app x2 f 1*v 2 ; app x1 g 1*v 1 ; app x0 f 1*v ; obligation 1 ; hyp guard 1*v ; goal -1*x0 -1*x1 1*x2 ; rule R9 x2 x1 x0 0 1 0 1
R9-step | refused | a step of two | @SPEC ; app x2 f 1*v 3 ; app x1 f 1*v 1 ; app x0 f 1*v ; obligation 1 ; hyp guard 1*v ; goal -1*x0 -1*x1 1*x2 ; rule R9 x2 x1 x0 0 1 0 1
R9-step | refused | the argument may be negative | @SPEC ; @STEP ; obligation 1 ; hyp guard 1*v 1 ; goal -1*x0 -1*x1 1*x2 ; rule R9 x2 x1 x0 0 1 0 1
R11 | malformed | no words | obligation 1 ; goal 0 ; rule R11
R11 | malformed | no value | obligation 1 ; goal 0 ; rule R11 v 1
R11 | refused | the body has rule R1 | @TRUE ; obligation 2 ; hyp guard 1*n ; goal 0 ; rule R11 v 1 1*n
R11 | refused | another variable | @BOUND ; obligation 3 ; hyp guard 1*n ; hyp guard -1*n 2 ; goal -1*v 2 ; rule R11 w 2 1*n
R11 | refused | the value has the variable | @BOUND ; obligation 3 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal -1*v 2 ; rule R11 v 2 1*v
R11 | refused | the value is an app | @SPEC ; app a f 0 ; @BOUND ; obligation 3 ; hyp guard 1*a ; hyp guard -1*a 2 ; goal -1*a 2 ; rule R11 v 2 1*a
R11 | refused | the value is a product | mono mono$1$a$b a b ; @BOUND ; obligation 3 ; hyp guard 1*mono$1$a$b ; hyp guard -1*mono$1$a$b 2 ; goal -1*mono$1$a$b 2 ; rule R11 v 2 1*mono$1$a$b
R11 | refused | a hyp of the body is missing | obligation 1 ; hyp guard -1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal -1 ; rule R1 1 0 0 0 ; obligation 2 ; hyp guard -1 ; goal -1 ; rule R4 v 3 1 ; obligation 3 ; hyp guard 1*n ; hyp guard -1*n 2 ; goal -1 ; rule R11 v 2 1*n
R11 | refused | a square of the variable | mono mono$1$v$v v v ; obligation 1 ; hyp guard 1*v ; hyp guard -1*v 2 ; goal 1*mono$1$v$v ; rule R13 0 1*v ; obligation 2 ; goal 1*mono$1$v$v ; rule R4 v 3 1 ; obligation 3 ; hyp guard 1*n ; hyp guard -1*n 2 ; goal 1*mono$1$v$v ; rule R11 v 2 1*n
R11 | refused | the value may be negative | @BOUND ; obligation 3 ; hyp guard -1*n 2 ; goal -1*n 2 ; rule R11 v 2 1*n
R11 | refused | the value may be the bound | @BOUND ; obligation 3 ; hyp guard 1*n ; hyp guard -1*n 3 ; goal -1*n 2 ; rule R11 v 2 1*n
R12 | refused | no name with the factor 1 | obligation 1 ; hyp guard 1*c ; goal 1*c ; rule R1 1 1 ; obligation 2 ; hyp guard 2*a -2*b ; hyp guard -2*a 2*b ; hyp guard 1*c ; goal 2*a -2*b 1*c ; rule R12 1 2 1 1
R12 | refused | a product of the image is not declared | mono mono$1$i$k i k ; obligation 1 ; goal 0 ; rule R1 1 ; obligation 2 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; goal 1*mono$1$i$k ; rule R12 1 2 0 1
R13 | malformed | no words | obligation 1 ; goal 0 ; rule R13
R13 | refused | a negative rest | mono mono$1$a$a a a ; obligation 1 ; goal 1*mono$1$a$a -1 ; rule R13 -1 1*a
R13 | refused | a product is not declared | obligation 1 ; goal 0 ; rule R13 0 1*a
R14 | malformed | five words | cell o r 0 0 ; cell n r 1 0 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n n
R14 | malformed | the direction 2 | cell o r 0 0 ; cell n r 1 0 ; store r 0 1 1 5 ; obligation 1 ; goal -1*n 1*o ; rule R14 0 2 o n
R14 | malformed | the case 3 | cell o r 0 0 ; cell n r 1 0 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 3 0 o n
R14 | malformed | the first name is not a cell | cell n r 1 0 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | malformed | the second name is not a cell | cell o r 0 0 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | refused | no store | cell o r 0 0 ; cell n r 1 0 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | refused | a constant store and a read at a name | cell o r 0 1*i ; cell n r 1 1*i ; store r 0 1 0 7 ; obligation 1 ; goal 1*n -7 ; rule R14 2 0 o n
R14 | refused | another region | cell o r 0 0 ; cell n q 1 0 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | refused | another index | cell o r 0 0 ; cell n r 1 2 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | refused | one version too far | cell o r 0 0 ; cell n r 2 0 ; store r 0 1 1 5 ; store r 1 2 0 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R14 | refused | the wrong case for constants | cell o r 0 1 ; cell n r 1 1 ; store r 0 1 1 5 ; obligation 1 ; goal 1*n -1*o ; rule R14 0 0 o n
R15 | malformed | three words | rapp s r 0 0 ; obligation 1 ; goal 1*s ; rule R15 0 s s
R15 | malformed | the direction 2 | rapp s r 0 0 ; obligation 1 ; goal -1*s ; rule R15 2 s
R15 | malformed | the name is not a rapp | obligation 1 ; goal 1*s ; rule R15 0 s
R15 | refused | a cell is missing | rapp s r 0 2 ; cell a r 0 0 ; obligation 1 ; goal -1*a 1*s ; rule R15 0 s
R15 | refused | a cell of another version | rapp s r 0 1 ; cell a r 1 0 ; obligation 1 ; goal -1*a 1*s ; rule R15 0 s
R16 | malformed | one word | obligation 1 ; goal 0 ; rule R16 1
R16 | refused | no certificate | obligation 1 ; hyp guard 0 ; goal 0 ; rule R16 1 1
R16 | refused | the first number is the goal | mono mono$1$x$x x x ; obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R16 2 1 0 1 0
R16 | refused | the second number is the goal | mono mono$1$x$x x x ; obligation 1 ; hyp guard 1*x ; goal 1*x ; rule R16 1 2 0 1 0
R16 | refused | the first number is 0 | mono mono$1$a$b a b ; obligation 1 ; hyp guard 1*a ; hyp guard 1*b ; goal 1*mono$1$a$b ; rule R16 0 1 0 0 1 1
R16 | refused | the second number is 0 | mono mono$1$a$b a b ; obligation 1 ; hyp guard 1*a ; hyp guard 1*b ; goal 1*mono$1$a$b ; rule R16 1 0 0 0 1 1
R16 | refused | the product is not declared | obligation 1 ; hyp guard 1*a ; hyp guard 1*b ; goal 0 ; rule R16 1 2 0 0 1 1
R16 | refused | the product has another scale | obligation 1 ; hyp guard -17 ; hyp guard 1 ; goal 5 ; rule R16 1 2 0 0 0 16777216
cell | refused | no obligation has the goal | obligation 1 ; hyp cell 1*a ; goal 1*a ; rule R1 1 1
cell | refused | the goal belongs to rule R1 | obligation 1 ; hyp guard 1*a ; goal 1*a ; rule R1 1 1 ; obligation 2 ; hyp cell 1*a ; goal 1*a ; rule R1 1 1
cell | refused | the goal comes later | cell o r 0 0 ; cell n r 1 0 ; store r 0 1 1 5 ; obligation 1 ; hyp cell 1*n -1*o ; goal 1*n -1*o ; rule R1 1 1 ; obligation 2 ; goal 1*n -1*o ; rule R14 0 0 o n
cell | refused | the case fact is missing | cell o r 0 1*i ; cell n r 1 1*i ; store r 0 1 s 5 ; obligation 1 ; hyp guard -1*i 1*s -1 ; goal 1*n -1*o ; rule R14 0 0 o n ; obligation 2 ; hyp cell 1*n -1*o ; goal 1*n -1*o ; rule R1 1 1
cell | refused | half of the case fact is missing | cell o r 0 1*i ; cell n r 1 1*i ; store r 0 1 s 5 ; obligation 1 ; hyp guard 1*i -1*s ; hyp guard -1*i 1*s ; goal 1*n -5 ; rule R14 2 0 o n ; obligation 2 ; hyp guard 1*i -1*s ; hyp cell 1*n -5 ; goal 1*n -5 ; rule R1 0 1 1
cell | refused | the case fact is missing in a child of R5 | cell o r 0 1*i ; cell n r 1 1*i ; store r 0 1 s 5 ; obligation 1 ; hyp guard -1*i 1*s -1 ; goal 1*n -1*o ; rule R14 0 0 o n ; obligation 2 ; hyp cell 1*n -1*o ; hyp guard 1*i ; goal 1*n -1*o ; rule R1 1 0 1 ; obligation 3 ; hyp cell 1*n -1*o ; hyp guard -1*i -1 ; goal 1*n -1*o ; rule R1 1 0 1 ; obligation 4 ; goal 1*n -1*o ; rule R5 1*i 2 3
cost | malformed | an obligation after a block | @TRUE ; cost f 0 | 1 ; part 1 one ; total 1 1 ; obligation 2 ; goal 0 ; rule R1 1
cost | malformed | two forms in a head | @TRUE ; cost f 0 | 1 | 1 ; part 1 one ; total 1 1
cost | malformed | a number too many in the total | @TRUE ; cost f 0 | 1 ; part 1 one ; total 1 1 1
cost | malformed | the first part has the number 2 | @TRUE ; cost f 0 | 1 ; part 2 one ; total 1 1
cost | malformed | a form after one | @TRUE ; cost f 0 | 1 ; part 1 one | 1 ; total 1 1
cost | malformed | the counter of a loop is declared | ilog2 k 1*n ; obligation 1 ; hyp req 1*n ; goal 1*n ; rule R1 1 1 ; obligation 2 ; hyp guard -1*k 1*n -1 ; goal -1*k 1*n -1 ; rule R1 1 1 ; obligation 3 ; goal 0 ; rule R1 1 ; cost f 0 n | 1*n 1 ; part 1 zero ; part 2 iter 1 k 1 2 | 1*n ; total 2 3
cost | refused | the total rests on an induction | obligation 1 ; goal 1 ; rule R1 1 ; obligation 2 ; hyp guard 1*k 1 ; hyp guard 1*k ; goal 1*k 2 ; rule R1 1 0 1 ; obligation 3 ; goal 1*k 1 ; rule R3 k 1 2 ; cost f 0 k | 1*k 2 ; part 1 one ; total 1 3
cost | refused | a coefficient of 2^24 + 1 | @SAME ; cost f 0 a b | 16777216*mono$1$a$b 1*mono$1$b$a 1 ; part 1 one ; total 1 1
"""


def lines(count, make):
    return "".join(make(index) + "\n" for index in range(count)).encode()


def built():
    true = corpus.expand([MACROS["@TRUE"]])
    yield "text", "malformed", "no newline at the end", true[:-1]
    yield "text", "malformed", "no newline after a declaration", b"mono mono$1$a$b a b"
    yield "text", "malformed", "an empty line", true + b"\n"
    yield "text", "malformed", "only a newline", b"\n"
    yield "text", "malformed", "a carriage return at the end of a line", true.replace(b"goal 0\n", b"goal 0\r\n")
    yield "text", "malformed", "another word for what", true.replace(b"what w\n", b"what-w\n")
    yield "text", "malformed", "what without a space", true.replace(b"what w\n", b"what\n")
    yield "text", "malformed", "no help line", true.replace(b"help h\n", b"")
    yield "text", "malformed", "the file ends before the rule", true.replace(b"rule R1 1\n", b"")
    yield "text", "malformed", "three words in the line of the obligation", true.replace(b"obligation 1\n", b"obligation 1 1\n")
    yield "text", "limit", "a number with 5000 digits", true.replace(b"goal 0\n", b"goal " + b"9" * 5000 + b"\n")
    yield "text", "limit", "65 hyps", true.replace(b"goal 0\n", b"hyp guard 0\n" * 65 + b"goal 0\n").replace(b"R1 1", b"R1" + b" 0" * 65 + b" 1")
    yield "text", "limit", "4097 obligations", b"".join(true.replace(b"obligation 1\n", b"obligation %d\n" % n) for n in range(1, 4098))
    yield "text", "limit", "270337 certificate numbers", true.replace(b"R1 1", b"R1" + b" 0" * 270337)
    yield "text", "limit", "a file above 4 MiB", corpus.awk_file("selfhost/tests/proof/format/size_4mib_1.awk")
    numbers = " 1 1 0 0 1"
    yield "declaration", "limit", "9 spec lines", lines(9, lambda n: "spec f%d" % n + numbers) + lines(9, lambda n: "src f%d" % n + numbers)
    head = ("spec f%s\nsrc f%s\n" % (numbers, numbers)).encode()
    yield "declaration", "limit", "257 app lines", head + lines(257, lambda n: "app a%d f %d" % (n, n))
    yield "declaration", "limit", "65 mono lines", lines(65, lambda n: "mono mono$1$a$x%d a x%d" % (n, n))
    yield "declaration", "limit", "65 cell lines", lines(65, lambda n: "cell c%d r 0 %d" % (n, n))
    yield "declaration", "limit", "33 store lines", lines(33, lambda n: "store r %d %d 0 0" % (n, n + 1))
    yield "declaration", "limit", "33 rapp lines", lines(33, lambda n: "rapp s%d r 0 1" % n)
    many = " ".join("p%d" % n for n in range(32769))
    yield "cost", "limit", "32769 parameters and no part", true + ("cost f 0 %s | 1\n" % many).encode()
    yield "cost", "limit", "8193 parts in a block", true + corpus.expand([chain("f", 8193)])
    yield "cost", "limit", "1025 blocks", true + corpus.expand([chain("f%d" % n, 1) for n in range(1025)])
    yield "cost", "limit", "more than 32768 parts", true + corpus.expand([chain("f%d" % n, 8191) for n in range(4)] + [chain("g", 5)])
    yield "cost", "refused", "a product of 9 atoms", corpus.expand([power(9)])
    yield "cost", "refused", "72 products that cancel", corpus.expand([products(9, 8)])
    yield "R16", "limit", "a sum of 1025 entries", corpus.awk_file("selfhost/tests/proof/format/r16_sum_1025.awk")
    yield "R11", "refused", "an app in the argument of an app", corpus.expand([
        recurrence("q", "spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; app q f 0", True)])
    yield "R11", "refused", "a product in the argument of an app", corpus.expand([
        recurrence("mono$1$b$c", "spec f 1 1 0 0 1 ; src f 1 1 0 0 1 ; mono mono$1$b$c b c", True)
        .replace("mono mono$1$b$c b c ; ", "", 1).replace("obligation 1 ;", "mono mono$1$b$c b c ; obligation 1 ;", 1)])
    text = " ; ".join(part for part in recurrence("q", "spec f 1 1 0 0 1 ; src f 1 1 0 0 1", False).split(" ; "))
    yield "R11", "refused", "an app at the new argument is not declared", corpus.expand([
        text.replace("goal -1*y0 -1*y1 1*y2", "goal 0")])
    yield "R11", "refused", "the square of the variable in the argument of an app", corpus.expand([nested()])


ACCEPTED = """
an app at a plain name plus the variable | @INSTANCE
an equality that no hyp needs | mono mono$1$i$k i k ; obligation 1 ; hyp guard 1*c ; goal 1*c ; rule R1 1 1 ; obligation 2 ; hyp guard 1*i -1*j ; hyp guard -1*i 1*j ; hyp guard 1*mono$1$i$k ; hyp guard 1*c ; goal 1*c ; rule R2 1 2 0 1
the product comes before the spec line | mono mono$1$a$b a b ; spec f 1 1 0 0 1 ; src f 1 1 0 0 1
a store whose value is the read before it | cell n bal 0 1*i ; store bal 0 1 i 1*n 1
"""


def expanded(text):
    text = text.replace("@INSTANCE", recurrence("q", MACROS["@SPEC"], True))
    for name, value in MACROS.items():
        text = text.replace(name, value)
    return corpus.expand([text])


def table(text):
    return [line for line in text.split("\n") if line]


def cases():
    for line in table(CASES):
        rule, verdict, name, text = line.split(" | ", 3)
        yield rule + ": " + name, rule, verdict, expanded(text)
    for rule, verdict, name, data in built():
        yield rule + ": " + name, rule, verdict, data
    for name, verdict, data in test_extension.examples():
        if verdict != "accepted":
            yield "extension: " + name, "extension", verdict, data


def accepted():
    for name, verdict, data in test_extension.examples():
        if verdict == "accepted":
            yield "extension: " + name, data
    for line in table(ACCEPTED):
        name, text = line.split(" | ", 1)
        yield name, expanded(text)
    true = corpus.expand([MACROS["@TRUE"]])
    yield "8191 parts in each of 4 blocks and 4 more", true + corpus.expand([chain("f%d" % n, 8191) for n in range(4)] + [chain("g", 3), chain("h", 1)])
    yield "1024 blocks", true + corpus.expand([chain("f%d" % n, 1) for n in range(1024)])
    yield "a product of 8 atoms", corpus.expand([power(8)])
    yield "64 products that cancel", corpus.expand([products(8, 8)])
