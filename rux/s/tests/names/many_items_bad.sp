# more than 64 actions: a chain of 80, each caller above its callee, so an error takes one round a link

action a79(x: int)
    try a78(x)

action a78(x: int)
    try a77(x)

action a77(x: int)
    try a76(x)

action a76(x: int)
    try a75(x)

action a75(x: int)
    try a74(x)

action a74(x: int)
    try a73(x)

action a73(x: int)
    try a72(x)

action a72(x: int)
    try a71(x)

action a71(x: int)
    try a70(x)

action a70(x: int)
    try a69(x)

action a69(x: int)
    try a68(x)

action a68(x: int)
    try a67(x)

action a67(x: int)
    try a66(x)

action a66(x: int)
    try a65(x)

action a65(x: int)
    try a64(x)

action a64(x: int)
    try a63(x)

action a63(x: int)
    try a62(x)

action a62(x: int)
    try a61(x)

action a61(x: int)
    try a60(x)

action a60(x: int)
    try a59(x)

action a59(x: int)
    try a58(x)

action a58(x: int)
    try a57(x)

action a57(x: int)
    try a56(x)

action a56(x: int)
    try a55(x)

action a55(x: int)
    try a54(x)

action a54(x: int)
    try a53(x)

action a53(x: int)
    try a52(x)

action a52(x: int)
    try a51(x)

action a51(x: int)
    try a50(x)

action a50(x: int)
    try a49(x)

action a49(x: int)
    try a48(x)

action a48(x: int)
    try a47(x)

action a47(x: int)
    try a46(x)

action a46(x: int)
    try a45(x)

action a45(x: int)
    try a44(x)

action a44(x: int)
    try a43(x)

action a43(x: int)
    try a42(x)

action a42(x: int)
    try a41(x)

action a41(x: int)
    try a40(x)

action a40(x: int)
    try a39(x)

action a39(x: int)
    try a38(x)

action a38(x: int)
    try a37(x)

action a37(x: int)
    try a36(x)

action a36(x: int)
    try a35(x)

action a35(x: int)
    try a34(x)

action a34(x: int)
    try a33(x)

action a33(x: int)
    try a32(x)

action a32(x: int)
    try a31(x)

action a31(x: int)
    try a30(x)

action a30(x: int)
    try a29(x)

action a29(x: int)
    try a28(x)

action a28(x: int)
    try a27(x)

action a27(x: int)
    try a26(x)

action a26(x: int)
    try a25(x)

action a25(x: int)
    try a24(x)

action a24(x: int)
    try a23(x)

action a23(x: int)
    try a22(x)

action a22(x: int)
    try a21(x)

action a21(x: int)
    try a20(x)

action a20(x: int)
    try a19(x)

action a19(x: int)
    try a18(x)

action a18(x: int)
    try a17(x)

action a17(x: int)
    try a16(x)

action a16(x: int)
    try a15(x)

action a15(x: int)
    try a14(x)

action a14(x: int)
    try a13(x)

action a13(x: int)
    try a12(x)

action a12(x: int)
    try a11(x)

action a11(x: int)
    try a10(x)

action a10(x: int)
    try a9(x)

action a9(x: int)
    try a8(x)

action a8(x: int)
    try a7(x)

action a7(x: int)
    try a6(x)

action a6(x: int)
    try a5(x)

action a5(x: int)
    try a4(x)

action a4(x: int)
    try a3(x)

action a3(x: int)
    try a2(x)

action a2(x: int)
    try a1(x)

action a1(x: int)
    try a0(x)

action a0(x: int)
    reject Deep if x > 0

action other(x: int)
    reject Other if x > 0

main
    try a79(1)
    else Other
        io.print("no")
