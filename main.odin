package calcstack

import "core:flags"
import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:unicode"

// Stack based calculator
// 1 + 2 should be written as 1 2 +

Num :: f64

Noop :: struct {}
Return :: struct {}
Call :: struct {
	new_pc: int,
}

MonOp :: enum {
	Drop,
	Dup,
	Print,
}

BinOp :: enum {
	Plus,
	Minus,
	Mult,
	Div,
	Mod,
	Swap,
}


Loop :: struct {
	less:    bool,
	greater: bool,
	eq:      bool,
	end:     int,
}

If :: struct {
	less:        bool,
	greater:     bool,
	eq:          bool,
	else_branch: int,
}

Jump :: struct {
	new_pc: int,
}

Proc :: struct {
	end: int,
}

populate_scope :: proc(tok: ^Token, end_idx: int) {
	switch &v in tok.value {
	case Loop:
		v.end = end_idx
	case If:
		v.else_branch = end_idx
	case Jump:
		v.new_pc = end_idx
	case Proc:
		v.end = end_idx
	case MonOp, BinOp, f64, Noop, Call, Return:
		assert(false)
	}
}

Token :: struct {
	value:   union {
		Noop,
		Num,
		MonOp,
		BinOp,
		Loop,
		Jump,
		If,
		Proc,
		Call,
		Return,
	},
	literal: string,
	file:    string,
	line:    int,
	col:     int,
}


ParseError :: struct {
	message: string,
	token:   Token,
}
EvalError :: struct {
	message:     string,
	top_ofstack: []Num,
	token:       Token,
}

lex :: proc(src_code: string, filename: string) -> [dynamic]Token {
	tokens := make([dynamic]Token)
	line_num := 1
	col_num := 0
	current_token: Token
	current_start := 0
	for c, i in src_code {
		col_num += 1
		defer if c == '\n' {line_num += 1; col_num = 0}
		if !strings.is_space(c) {continue}
		if current_start != i {
			current_token.literal = src_code[current_start:i]
			current_token.file = filename
			append(&tokens, current_token)
		}
		current_start = i + 1
		current_token = Token {
			line = line_num,
			col  = col_num + 1,
		}
	}
	if current_start < len(src_code) {
		current_token.literal = src_code[current_start:]
		current_token.file = filename
		append(&tokens, current_token)
	}
	return tokens
}


Scope_Parse_Stack_Entry :: struct {
	scope_haver_index: int,
	end_marker:        string,
}

tokenize :: proc(toks: []Token) -> [dynamic]ParseError {
	scope_stack := make([dynamic]Scope_Parse_Stack_Entry)
	defer delete(scope_stack)

	proc_locations := make(map[string]int)
	defer delete(proc_locations)

	pok: bool
	errors := make([dynamic]ParseError)
	not_found := make([dynamic]int)
	defer delete(not_found)
	for &t, i in toks {
		number := true
		for c in t.literal {
			if !unicode.is_digit(c) {number = false; break}
		}
		if number {
			t.value, pok = strconv.parse_f64(t.literal)
			assert(pok)
			continue
		}

		switch t.literal {
		case "+":
			t.value = BinOp.Plus
		case "-":
			t.value = BinOp.Minus
		case "*":
			t.value = BinOp.Mult
		case "%":
			t.value = BinOp.Mod
		case "/":
			t.value = BinOp.Div
		case "swap":
			t.value = BinOp.Swap
		case "dup":
			t.value = MonOp.Dup
		case "drop":
			t.value = MonOp.Drop
		case "print":
			t.value = MonOp.Print
		case "loop-lt", "loop-leq", "loop-gt", "loop-geq", "loop-eq", "loop-neq":
			t.value = Loop {
				less    = t.literal ==
					"loop-lt" || t.literal == "loop-leq" || t.literal == "loop-neq",
				greater = t.literal ==
					"loop-gt" || t.literal == "loop-geq" || t.literal == "loop-neq",
				eq      = t.literal ==
					"loop-leq" || t.literal == "loop-geq" || t.literal == "loop-eq",
			}
			append(
				&scope_stack,
				Scope_Parse_Stack_Entry{scope_haver_index = i, end_marker = "end-loop"},
			)

		case "end-loop":
			if scope_stack[len(scope_stack) - 1].end_marker != "end-loop" {
				err := ParseError {
					token   = t,
					message = fmt.tprintf("Unexpected 'end-loop'"),
				}
				append(&errors, err)
			}
			shi := pop(&scope_stack).scope_haver_index
			t.value = Jump {
				new_pc = shi,
			}
			populate_scope(&toks[shi], i)

		case "if-lt", "if-leq", "if-gt", "if-geq", "if-eq", "if-neq":
			t.value = If {
				less    = t.literal == "if-lt" || t.literal == "if-leq" || t.literal == "if-neq",
				greater = t.literal == "if-gt" || t.literal == "if-geq" || t.literal == "if-neq",
				eq      = t.literal == "if-leq" || t.literal == "if-geq" || t.literal == "if-eq",
			}
			append(
				&scope_stack,
				Scope_Parse_Stack_Entry{scope_haver_index = i, end_marker = "else"},
			)

		case "else":
			if scope_stack[len(scope_stack) - 1].end_marker != t.literal {
				err := ParseError {
					token   = t,
					message = fmt.tprintf("Unexpected %v", t.literal),
				}
				append(&errors, err)
			}
			shi := pop(&scope_stack).scope_haver_index
			t.value = Jump{}
			append(
				&scope_stack,
				Scope_Parse_Stack_Entry{scope_haver_index = i, end_marker = "end-if"},
			)
			populate_scope(&toks[shi], i + 1)
		case "end-if":
			if scope_stack[len(scope_stack) - 1].end_marker != t.literal {
				err := ParseError {
					token   = t,
					message = fmt.tprintf("Unexpected %v", t.literal),
				}
				append(&errors, err)
			}
			shi := pop(&scope_stack).scope_haver_index
			populate_scope(&toks[shi], i + 1)
			t.value = Noop{}
		case "end-proc":
			if scope_stack[len(scope_stack) - 1].end_marker != t.literal {
				err := ParseError {
					token   = t,
					message = fmt.tprintf("Unexpected %v", t.literal),
				}
				append(&errors, err)
			}
			shi := pop(&scope_stack).scope_haver_index
			populate_scope(&toks[shi], i)
			t.value = Return{}
		}
		if strings.starts_with(t.literal, "proc:") {
			name := t.literal[len("proc:"):]
			proc_locations[name] = i
			t.value = Proc{}
			append(
				&scope_stack,
				Scope_Parse_Stack_Entry{scope_haver_index = i, end_marker = "end-proc"},
			)
		}
		if t.value != nil {continue}

		append(&not_found, i)
	}
	for nf in not_found {
		t := &toks[nf]
		if t.literal in proc_locations {
			t.value = Call {
				new_pc = proc_locations[t.literal],
			}
			continue
		}
		fmt.println(proc_locations)
		err := ParseError {
			token   = t^,
			message = "Could not parse",
		}
		append(&errors, err)
	}
	if len(scope_stack) != 0 {
		err := ParseError {
			token   = toks[len(toks) - 1],
			message = "Unexpected EOF, did not close scope",
		}
		append(&errors, err)
	}
	if len(errors) == 0 {delete(errors); return nil}
	return errors
}

eval :: proc(toks: []Token) -> Maybe(EvalError) {
	stack := make([dynamic]Num)
	defer delete(stack)
	call_stack := make([dynamic]int)
	defer delete(call_stack)
	pc := 0
	for pc < len(toks) {
		log.log(.Debug, "pc = ", pc, stack[:])
		t := toks[pc]
		switch v in t.value {
		case Noop:
		case Num:
			append(&stack, v)
		case MonOp:
			if len(stack) < 1 {
				err := EvalError {
					message     = "Mono operation need 1 arguments",
					top_ofstack = slice.clone(stack[:], context.temp_allocator),
					token       = t,
				}
				return err
			}
			switch v {
			case .Print:
				v := pop(&stack)
				fmt.println(v)
			case .Drop:
				pop(&stack)
			case .Dup:
				append(&stack, stack[len(stack) - 1])
			}
		case BinOp:
			if len(stack) < 2 {
				err := EvalError {
					message     = "Binary operation needs 2 arguments",
					top_ofstack = slice.clone(stack[:], context.temp_allocator),
					token       = t,
				}
				return err
			}
			b := pop(&stack)
			a := pop(&stack)
			c := a
			switch v {
			case .Plus:
				c = a + b
			case .Minus:
				c = a - b
			case .Mult:
				c = a * b
			case .Div:
				c = a / b
			case .Mod:
				c = math.remainder(a, b)
			case .Swap:
				append(&stack, b)
				c = a
			}
			append(&stack, c)
		case Loop:
			if len(stack) < 2 {
				err := EvalError {
					message     = "Loops consume 2 arguments for the comparison",
					top_ofstack = slice.clone(stack[:], context.temp_allocator),
					token       = t,
				}
				return err
			}
			b := pop(&stack)
			a := pop(&stack)
			should_loop := v.eq && (a == b) || (v.less && a < b) || (!v.less && a > b)
			if !should_loop {pc = v.end}
		case Jump:
			pc = v.new_pc - 1
		case If:
			if len(stack) < 2 {
				err := EvalError {
					message     = "If consume 2 arguments for the comparison",
					top_ofstack = slice.clone(stack[:], context.temp_allocator),
					token       = t,
				}
				return err
			}
			b := pop(&stack)
			a := pop(&stack)
			if_else_pred := v.eq && (a == b) || (v.less && a < b) || (v.greater && a > b)
			if !if_else_pred {pc = v.else_branch}
		case Proc:
			pc = v.end
		case Call:
			append(&call_stack, pc)
			pc = v.new_pc
		case Return:
			pc = pop(&call_stack)
		}
		pc += 1
	}
	fmt.println(stack)
	return nil
}


main :: proc() {
	Options :: struct {
		file: ^os.File `args:"pos=0,file=r" usage:"Input file"`,
	}
	// context.logger = log.create_console_logger()
	// toks := lex("0 dup 5 loop-lt dup print 1 + dup 5 end-loop", "")
	// toks := lex( "proc:dupe end-proc 0 dup 20 loop-lt dup  2 % 0 if-eq  dup print else end-if 1 + dup 20 end-loop dupe", "",)
	// "proc:square dup * end-proc 0 dup 20 loop-leq dup square print 1 + dup 20 end-loop",
	opt: Options
	flags.parse_or_exit(&opt, os.args, .Odin)
	if opt.file == nil {
		opt.file = os.stdin
	}
	data, rerr := os.read_entire_file_from_file(opt.file, context.allocator)
	if rerr != nil {
		fmt.eprintln(rerr)
		panic("could not read file")
	}
	finfo, ferr := os.fstat(opt.file, context.allocator)
	if rerr != nil {
		fmt.eprintln(ferr)
		panic("could not get file info")
	}
	defer os.file_info_delete(finfo, context.allocator)
	src_code := string(data)

	toks := lex(src_code, finfo.fullpath)
	errs := tokenize(toks[:])
	for err in errs {
		fmt.println(err)
	}
	for t, i in toks {
		fmt.println(i, t)
	}
	err := eval(toks[:])
	if err != nil {
		fmt.println(err)
	}
}
