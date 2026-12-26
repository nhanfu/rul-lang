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
