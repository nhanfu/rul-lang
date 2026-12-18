#!/usr/bin/env python3
# selfhost/issue/cls.py: prints the K_CLS line of parts/99_data.rul, the byte classes of the
# redaction passes (parts/62_redact.rul `cl(b, k)`): table k >> 3, bit k & 7 of byte b. The classes
# follow the byte predicates of src/issue_report.rs (is_token_delimiter, is_url_userinfo_hard_stop,
# is_unix_home_seg_stop, ...).
ws=set(b'\t\n\x0c\r ')
def ctl(b): return b<32 or b==127
def al(b): return 65<=b<=90 or 97<=b<=122
def dg(b): return 48<=b<=57
def an(b): return al(b) or dg(b)
def up(b): return 65<=b<=90
def hx(b): return dg(b) or 65<=b<=70 or 97<=b<=102
def ins(b,s): return b in set(s.encode())
C=[
 lambda b: b in ws,                    #0 ws
 ctl,                                  #1
 al,                                   #2
 dg,                                   #3
 an,                                   #4
 up,                                   #5
 hx,                                   #6
 lambda b: b in ws or ins(b,"\"',;)]}>`"),   #7 tokdelim
 lambda b: b in ws or ctl(b) or ins(b,"/?#\"`<>{}"), #8 uihs
 lambda b: ctl(b) or ins(b,"\"'`<>|:;,)]}"),  #9 useg
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|:;,)]}"), #10 uusr
 lambda b: ctl(b) or ins(b,"\"'`<>|:;,)]}?*"), #11 wseg
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|:;,)]}?*"), #12 wusr
 lambda b: ins(b,"\\/"),               #13 wsep
 lambda b: an(b) or b==95,             #14 ident
 lambda b: an(b) or ins(b,"+-."),      #15 schemech
 lambda b: an(b) or ins(b,"-._:%"),    #16 hostch
 lambda b: an(b) or ins(b,"+/=-_"),    #17 pemch
 lambda b: an(b) or ins(b,"+-._"),     #18 schemebad
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|;,()[]{}=:"), #19 pathstop
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|;,(){}"),     #20 urlstop
 lambda b: hx(b) or ins(b,":.%"),      #21 v6ch
 lambda b: ins(b," \t"),               #22 sptab
 lambda b: ins(b,"\r\n"),              #23 crlf
 lambda b: ins(b,"\"'"),               #24 quote
 lambda b: ins(b,"\r\n\"'"),           #25 authstop
 lambda b: an(b) or b==95 or b==45,    #26 sk token char
 lambda b: up(b) or dg(b),             #27 akia char
 lambda b: ctl(b) or ins(b,"\"'`<>|:;,)]}/"),  #28 useg or '/'
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|:;,)]}/"), #29 uusr or '/'
 lambda b: ctl(b) or ins(b,"\"'`<>|:;,)]}?*\\/"), #30 wseg or wsep
 lambda b: b in ws or ctl(b) or ins(b,"\"'`<>|:;,)]}?*\\/"), #31 wusr or wsep
 lambda b: b == 47,                     #32 '/'
]
out=bytearray(256*((len(C)+7)//8))
for k,f in enumerate(C):
    for b in range(256):
        if f(b): out[(k>>3)*256+b] |= 1<<(k&7)
print('  K_CLS = "' + ''.join('\\x%02x'%x for x in out) + '"')
