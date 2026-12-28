include "userspace/libraries/user.h"

define EXEC 1
define REDIR 2
define PIPE 3
define LIST 4
define BACK 5

define MAXARGS 10
define MAXCMDS 128

define O_RDONLY 0
define O_WRONLY 1
define O_RDWR 2
define O_CREATE 512

reserve ctype[MAXCMDS]
reserve ca[MAXCMDS]
reserve cb[MAXCMDS]
reserve cc[MAXCMDS]
reserve cd[MAXCMDS]
reserve argv[1280]
reserve shellbuf[100]

full ncmd
full parse_s
full parse_e
full tok_q
full tok_eq
full tok
reserve pipefd[2]

newcmd(kindv)
    auto c
    c = ncmd
    *(ctype + (c) * 4) = kindv
    ncmd = ncmd + 1
    if (ncmd >= MAXCMDS)
        panic("too many commands")
    return c

fork1()
    auto p
    p = fork()
    if (p == -1)
        panic("fork")
    return p

panic(msg)
    printf(2, "%s\n", msg)
    exit()

gettoken()
    auto x
    x = parse_s
    while (x < parse_e && strchr(" \t\r\n ", byte[x]))
        x = x + 1
    tok_q = x
    tok = byte[x]
    if (tok == 0)
        parse_s = x
        tok_eq = x
        return tok
    if (tok == 124 || tok == 40 || tok == 41 || tok == 59 || tok == 38 || tok == 60)
        x = x + 1
    else
        if (tok == 62)
            x = x + 1
            if (byte[x] == 62)
                tok = 43
                x = x + 1
            else
                tok = 62
        else
            tok = 97
            while (x < parse_e && !strchr(" \t\r\n ", byte[x]) && !strchr("<|>&;()", byte[x]))
                x = x + 1
    tok_eq = x
    while (x < parse_e && strchr(" \t\r\n ", byte[x]))
        x = x + 1
    parse_s = x
    return tok

peek(toks)
    auto x
    x = parse_s
    while (x < parse_e && strchr(" \t\r\n ", byte[x]))
        x = x + 1
    parse_s = x
    if (byte[x] && strchr(toks, byte[x]))
        return 1
    return 0

redirs(c)
    auto t
    auto r
    while (peek("<>"))
        t = gettoken()
        if (gettoken() != 97)
            panic("missing file for redirection")
        byte[tok_eq] = 0
        if (t == 60)
            r = newcmd(REDIR)
            *(ca + (r) * 4) = c
            *(cb + (r) * 4) = tok_q
            *(cc + (r) * 4) = O_RDONLY
            *(cd + (r) * 4) = 0
            c = r
        else
            r = newcmd(REDIR)
            *(ca + (r) * 4) = c
            *(cb + (r) * 4) = tok_q
            *(cc + (r) * 4) = O_WRONLY | O_CREATE
            *(cd + (r) * 4) = 1
            c = r
    return c

parseexec()
    auto r
    auto basev
    auto ac
    auto c
    auto t
    r = newcmd(EXEC)
    basev = r * MAXARGS * 4
    ac = 0
    c = redirs(r)
    while (!peek("|)&;"))
        t = gettoken()
        if (t == 0)
            break
        if (t != 97)
            panic("syntax")
        if (ac >= MAXARGS - 1)
            panic("too many args")
        byte[tok_eq] = 0
        *(argv + basev + ac * 4) = tok_q
        ac = ac + 1
        c = redirs(c)
    *(argv + basev + ac * 4) = 0
    *(cb + (r) * 4) = basev
    *(cc + (r) * 4) = ac
    return c

parseblock()
    auto c
    if (!peek("("))
        panic("parseblock")
    gettoken()
    c = parseline()
    if (!peek(")"))
        panic("syntax - missing )")
    gettoken()
    return redirs(c)

parsepipe()
    auto c
    auto r
    if (peek("("))
        c = parseblock()
    else
        c = parseexec()
    if (peek("|"))
        gettoken()
        r = newcmd(PIPE)
        *(ca + (r) * 4) = c
        *(cb + (r) * 4) = parsepipe()
        c = r
    return c

parseline()
    auto c
    auto r
    c = parsepipe()
    while (peek("&"))
        gettoken()
        r = newcmd(BACK)
        *(ca + (r) * 4) = c
        c = r
    if (peek(";"))
        gettoken()
        r = newcmd(LIST)
        *(ca + (r) * 4) = c
        *(cb + (r) * 4) = parseline()
        c = r
    return c

parsecmd(str)
    auto c
    parse_s = str
    parse_e = str + strlen(str)
    ncmd = 0
    c = parseline()
    peek("")
    if (parse_s != parse_e)
        printf(2, "leftovers: %s\n", parse_s)
        panic("syntax")
    return c

runcmd(c)
    auto typev
    auto basev
    typev = *(ctype + (c) * 4)
    if (typev == EXEC)
        basev = *(cb + (c) * 4)
        if (*(argv + basev) == 0)
            exit()
        if (exec(*(argv + basev), argv + basev) < 0)
            printf(2, "exec %s failed\n", *(argv + basev))
    else
        if (typev == REDIR)
            close(*(cd + (c) * 4))
            if (open(*(cb + (c) * 4), *(cc + (c) * 4)) < 0)
                printf(2, "open %s failed\n", *(cb + (c) * 4))
                exit()
            runcmd(*(ca + (c) * 4))
        else
            if (typev == LIST)
                if (fork1() == 0)
                    runcmd(*(ca + (c) * 4))
                wait()
                runcmd(*(cb + (c) * 4))
            else
                if (typev == PIPE)
                    if (pipe(pipefd) < 0)
                        panic("pipe")
                    if (fork1() == 0)
                        close(1)
                        dup(*(pipefd + 4))
                        close(*(pipefd + 0))
                        close(*(pipefd + 4))
                        runcmd(*(ca + (c) * 4))
                    if (fork1() == 0)
                        close(0)
                        dup(*(pipefd + 0))
                        close(*(pipefd + 0))
                        close(*(pipefd + 4))
                        runcmd(*(cb + (c) * 4))
                    close(*(pipefd + 0))
                    close(*(pipefd + 4))
                    wait()
                    wait()
                else
                    if (typev == BACK)
                        if (fork1() == 0)
                            runcmd(*(ca + (c) * 4))
    exit()

getcmd(buf, lim)
    printf(2, "B ")
    memset(buf, 0, lim)
    gets(buf, lim)
    if (byte[buf] == 0)
        return -1
    return 0

main()
    auto f
    while (1)
        f = open("console", O_RDWR)
        if (f < 0)
            break
        if (f >= 3)
            close(f)
            break
    while (getcmd(shellbuf, 100) >= 0)
        if (byte[shellbuf] == 99 && byte[shellbuf + 1] == 100 && byte[shellbuf + 2] == 32)
            byte[shellbuf + strlen(shellbuf) - 1] = 0
            if (chdir(shellbuf + 3) < 0)
                printf(2, "cannot cd %s\n", shellbuf + 3)
        else
            if (fork1() == 0)
                runcmd(parsecmd(shellbuf))
            wait()
    exit()
