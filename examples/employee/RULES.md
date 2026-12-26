# Business rules of the employee program

FILE holds a list of employees. Each has an ID, a name, a role and a salary. The program never writes two employees with one ID, but another program can;
the rules say what happens then.

| Rule | Command | What is correct |
|---|---|---|
| R1 | `add ID NAME ROLE SALARY` | After it, `find ID` prints this ID, name, role and salary. The new employee is the last one. The others are not changed. |
| R2 | `add` | When an employee has this ID, the command is refused with exit code 1. |
| R3 | `find ID` | Prints every employee with this ID and no other. When there is none, exit code 1. |
| R4 | `list` | Prints every employee once, in the order of FILE. |
| R5 | `update ID FIELD VALUE` | Changes only the named field, only of the employees with this ID. When there is none, exit code 1. |
| R6 | `remove ID` | Takes out every employee with this ID and no other; `find ID` then fails. When there is none, exit code 1. |
| R7 | all | A refused or failed command leaves FILE as it was, byte for byte. `find` and `list` never change FILE. |
| R8 | all | An ID or a salary given as an argument is a whole number from 0 to 999999999999999999, digits only. Any other text is refused with exit code 2. |
| R9 | `add`, `update` | A name has 1 to 1000 bytes and a role 1 to 500. As JSON text each has at most 1024. The text that is read back is the text that was given. |
| R10 | total | The sum of the salaries that `list` prints is the sum of the salaries in FILE. The program has no `total` command. |

## Status

Proved: the proof kernel accepts the contract for every input when `rulc` builds the program, and the build stops if it does not. `selfhost/check_employee_rules.sh`
breaks each contract or its function on purpose and expects the refusal. Tested: a named test of `selfhost/check_employee.sh`; `app_rule_random` compares the program with
a model on random commands. No rule is proved from the command line to the bytes of FILE; the last column says which part is not proved.

| Rule | Proved | Tested | Not proved |
|---|---|---|---|
| R1 | The new employee is written only when the scan found no employee with this ID (`write_new`, `scan`). | `app_rule_add`, `app_rule_random` | What `find` prints after `add`: a, b |
| R2 | A scan for `add` ends only without a match (`noted`, `scan`). | `app_rule_add`, `app_refused_change` | The exit code: b |
| R3 | Two IDs match exactly when they are equal (`order`, `matches`); `find` shows an employee exactly when it matches (`shown`). | `app_rule_same_id`, `app_paged_find`, `app_rule_random` | That the scan gives these functions the ID of the employee it shows: a. The printed text: b |
| R4 | `list` shows each employee it visits (`shown`); a page is left only after all its employees were visited (`page_done`). | `app_pages`, `app_large_file`, `app_rule_random` | That the pages hold every employee of FILE, in order: b |
| R5 | An employee is changed exactly when it matches, and else copied (`fate`). Without a match FILE is not replaced (`settle`, `replace`). | `app_rule_update_one_field`, `app_update`, `app_other_fields`, `app_rule_random` | That only the named field changes: a, b |
| R6 | An employee is left out exactly when it matches, and else copied (`fate`). Without a match FILE is not replaced. | `app_rule_remove`, `app_rule_same_id`, `app_rule_random` | That `find` fails in the next run: b |
| R7 | FILE is replaced only after an accepted change, when the last write and the close of the new file succeeded (`replace`). | `app_rule_random`, `app_refused_change`, `app_bad_file`, `app_busy` | That no other statement writes FILE, and what the system does with a rename: b |
| R8 | The number is never below 0 or above the limit that is passed in (`add_digit`, `arg_number`); an accepted one is at least 0 (`arg_id`, `arg_salary`). | `app_rule_limits` | That it is the number the digits say: c |
| R9 | An accepted name has at most 1000 bytes and a role at most 500 (`arg_text`); the JSON text has at most 1024 (`add`, `size`); the digits of an escape are right (`hex`). | `app_long_text`, `app_rule_random` | That the text read back is the same: a, b |
| R10 | Nothing. | `app_rule_salary_sum`, `app_rule_random` | The sum: b, and there is no function that adds salaries |

Reasons:

- a. An `ensures` about a region gives no fact to the caller, and a contract cannot name the value before the call. So a fact about stored data does not pass from one function
  to the next.
- b. The proof has no model of files, of system calls, or of JSON text.
- c. A contract cannot bound a product such as `10 * v` when v can pass 2^24, and a literal above 2^24 has no known value in a proof. The limit is therefore a parameter.

## Cost

Five functions of `staff/field.rux` have a `cost` clause: `size` 5, `at` 4, `hex` 3, `add` 12, `put` 112. A clause is an upper bound on the number of source statements that a call runs, by the
counting rules of `selfhost/design/cost-clauses.md`. The proof kernel checks it when `rulc` builds the program. It is not the exact number: a statement after an `if` with `return` is counted on both
paths, and a caller pays the clause of the function it calls. The longest runs take 4, 3, 2, 9 and 65 steps. The clauses do not change the bytes of the program.
No other function has a clause: the loops of the program end in system calls or call the JSON library.
