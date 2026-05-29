package calcstack

import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:unicode"

// Stack based calculator
// 1 + 2 should be written as 1 2 +

Num :: f64

MonOp :: enum {
	Drop,
	Dup,
}

BinOp :: enum {
	Plus,
	Minus,
	Mult,
	Div,
	Swap,
}

Token :: struct {
	value:   union {
		Num,
		MonOp,
		BinOp,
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
	top_ofstack: []f64,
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

tokenize :: proc(toks: ^[dynamic]Token) -> [dynamic]ParseError {
	pok: bool
	errors := make([dynamic]ParseError)
	for &t in toks {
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
		case "/":
			t.value = BinOp.Div
		case "swap":
			t.value = BinOp.Swap
		case "dup":
			t.value = MonOp.Dup
		case "drop":
			t.value = MonOp.Drop
		}
		if t.value != nil {continue}

		err := ParseError {
			token   = t,
			message = "Could not parse",
		}
		append(&errors, err)
	}
	if len(errors) == 0 {delete(errors); return nil}
	return errors
}

eval :: proc(toks: []Token) -> Maybe(EvalError) {
	stack := make([dynamic]f64)
	for t in toks {
		switch v in t.value {
		case f64:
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
			case .Swap:
				append(&stack, b)
				c = a
			}
			append(&stack, c)
		}
	}
	fmt.println(stack)
	delete(stack)
	return nil
}

main :: proc() {
	toks := lex("4 dup * ", "")
	for t in toks {
		fmt.println(t)
	}
	errs := tokenize(&toks)
	for err in errs {
		fmt.println(err)
	}
	err := eval(toks[:])
	if err != nil {
		fmt.println(err)
	}
}
