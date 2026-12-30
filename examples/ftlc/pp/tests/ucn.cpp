// universal character names in identifiers: an invalid one ends the identifier and is a token of its own
int \u0001x = 2;
int a\u00e9b = 3;
int \u00e9x = 4;
int \u0300x = 5;
int a\u0300b = 6;
int \U0001F600 = 7;
int \u0041 = 8;
int z\u0001q = 9;
int \uZZ = 1;
