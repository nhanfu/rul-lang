#if __has_builtin(__is_array)
BUILTIN_YES
#else
BUILTIN_NO
#endif
#if __has_builtin(__builtin_expect)
EXP_YES
#endif
#if __has_builtin(__nosuchthing)
NOPE_YES
#endif
