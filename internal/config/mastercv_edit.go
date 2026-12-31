package config

import (
	"cmp"
	"errors"
	"fmt"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"go.yaml.in/yaml/v3"
)

func ReadMasterCV(data []byte) (*MasterCV, []string, error) {
	var written, completed MasterCV
	var mistyped *yaml.TypeError
	if err := decodeStrictData(MasterCVFile, data, &written); err != nil && !errors.As(err, &mistyped) {
		return nil, nil, err
	}
	problems := []string{}
	if mistyped != nil {
		problems = append(problems, mistyped.Errors...)
	}
	decodeStrictData(MasterCVFile, data, &completed)
	completed.complete()
	written.Version = MasterCVVersion(data)
	fillLists(reflect.ValueOf(&written).Elem())
	return &written, append(problems, completed.problems()...), nil
}

func EditMasterCV(data []byte, want *MasterCV) (edited []byte, problems []string, err error) {
	have, _, err := ReadMasterCV(data)
	if err != nil {
		return nil, nil, err
	}
	was, asked := reflect.ValueOf(*have), reflect.ValueOf(*want)
	for _, f := range cvFields(asked.Type()) {
		if list := asked.Field(f.at); list.Kind() == reflect.Slice && list.IsNil() && was.Field(f.at).Len() > 0 {
			return nil, nil, fmt.Errorf("%s is missing from the edited resume: only an empty list removes what the file has", f.name)
		}
	}
	if same(was, asked) {
		return data, nil, nil
	}

	if edited, err = rewriteYAML(MasterCVFile, data, was, asked); err != nil {
		return nil, nil, err
	}
	got, problems, err := ReadMasterCV(edited)
	if err != nil {
		return nil, nil, fmt.Errorf("the edited resume cannot be read back: %w", err)
	}
	for _, f := range cvFields(asked.Type()) {
		if len(problems) == 0 && !same(reflect.ValueOf(*got).Field(f.at), asked.Field(f.at)) {
			return nil, nil, fmt.Errorf("the edited resume does not read back as asked: %s differs", f.name)
		}
	}
	return edited, problems, nil
}

func editYAML[T any](file string, data []byte, change func(*T) error) ([]byte, error) {
	var was, want, got T
	if err := decodeStrictData(file, data, &was); err != nil {
		return nil, err
	}
	decodeStrictData(file, data, &want)
	if err := change(&want); err != nil {
		return nil, err
	}
	asked := reflect.ValueOf(want)
	if same(reflect.ValueOf(was), asked) {
		return data, nil
	}
	edited, err := rewriteYAML(file, data, reflect.ValueOf(was), asked)
	if err != nil {
		return nil, err
	}
	if err := decodeStrictData(file, edited, &got); err != nil || !same(reflect.ValueOf(got), asked) {
		return nil, fmt.Errorf("the edited %s does not read back as asked: change it in the file", file)
	}
	return edited, nil
}

func rewriteYAML(file string, data []byte, was, want reflect.Value) ([]byte, error) {
	var doc yaml.Node
	if err := yaml.Unmarshal(data, &doc); err != nil {
		return nil, err
	}
	src, addedBreak := string(data), ""
	if src != "" && !strings.HasSuffix(src, "\n") {
		addedBreak = "\n"
	}
	e := newCVEditor(src + addedBreak)
	if len(doc.Content) == 0 || doc.Content[0].Tag == "!!null" {
		for _, f := range filled(want) {
			e.insert(len(e.src), "\n"+blockField(f.name, want.Field(f.at), 0)+"\n")
		}
	} else {
		e.value(doc.Content[0], was, want, false)
	}
	if e.err != nil {
		return nil, fmt.Errorf("%s: %w", file, e.err)
	}
	edited := strings.TrimSuffix(e.take(0, len(e.src)), addedBreak)
	if src == "" {
		edited = strings.TrimPrefix(edited, "\n")
	}
	return []byte(edited), nil
}

type cvField struct {
	at        int
	name      string
	omitEmpty bool
}

func cvFields(t reflect.Type) []cvField {
	var fields []cvField
	for i := range t.NumField() {
		name, option, _ := strings.Cut(t.Field(i).Tag.Get("yaml"), ",")
		if name != "-" && t.Field(i).IsExported() {
			fields = append(fields, cvField{i, name, option == "omitempty"})
		}
	}
	return fields
}

func fieldsOf(v reflect.Value) []cvField {
	if v.Kind() != reflect.Map {
		return cvFields(v.Type())
	}
	var fields []cvField
	for _, key := range v.MapKeys() {
		fields = append(fields, cvField{name: key.String()})
	}
	slices.SortFunc(fields, func(a, b cvField) int { return strings.Compare(a.name, b.name) })
	return fields
}

func (f cvField) of(v reflect.Value) reflect.Value {
	if v.Kind() != reflect.Map {
		return v.Field(f.at)
	}
	if value := v.MapIndex(reflect.ValueOf(f.name)); value.IsValid() {
		return value
	}
	return reflect.Zero(v.Type().Elem())
}

func filled(v reflect.Value) []cvField {
	return slices.DeleteFunc(fieldsOf(v), func(f cvField) bool { return empty(f.of(v)) })
}

func fillLists(v reflect.Value) {
	switch v.Kind() {
	case reflect.Struct:
		for _, f := range cvFields(v.Type()) {
			fillLists(v.Field(f.at))
		}
	case reflect.Slice:
		if v.IsNil() {
			v.Set(reflect.MakeSlice(v.Type(), 0, 0))
		}
		for i := range v.Len() {
			fillLists(v.Index(i))
		}
	}
}

func same(a, b reflect.Value) bool {
	switch a.Kind() {
	case reflect.Pointer:
		return a.IsNil() == b.IsNil() && (a.IsNil() || same(a.Elem(), b.Elem()))
	case reflect.Struct:
		for _, f := range cvFields(a.Type()) {
			if !same(a.Field(f.at), b.Field(f.at)) {
				return false
			}
		}
		return true
	case reflect.Map:
		for _, f := range append(fieldsOf(a), fieldsOf(b)...) {
			if !same(f.of(a), f.of(b)) {
				return false
			}
		}
		return true
	case reflect.Slice:
		if a.Len() != b.Len() {
			return false
		}
		for i := range a.Len() {
			if !same(a.Index(i), b.Index(i)) {
				return false
			}
		}
		return true
	}
	return a.Equal(b)
}

func empty(v reflect.Value) bool { return same(v, reflect.Zero(v.Type())) }

func inline(v reflect.Value) string {
	var parts []string
	switch v.Kind() {
	case reflect.String:
		return strconv.Quote(v.String())
	case reflect.Float64:
		return strconv.FormatFloat(v.Float(), 'f', -1, 64)
	case reflect.Pointer:
		return inline(v.Elem())
	case reflect.Slice:
		for i := range v.Len() {
			parts = append(parts, inline(v.Index(i)))
		}
		return "[" + strings.Join(parts, ", ") + "]"
	case reflect.Struct, reflect.Map:
		if b, ok := v.Interface().(Bullet); ok && len(b.Skills) == 0 {
			return strconv.Quote(b.Text)
		}
		for _, f := range filled(v) {
			parts = append(parts, f.name+": "+inline(f.of(v)))
		}
		return "{" + strings.Join(parts, ", ") + "}"
	}
	return fmt.Sprint(v)
}

func blockField(name string, v reflect.Value, indent int) string {
	return strings.Repeat(" ", indent) + name + ":" + blockValue(v, indent)
}

func blockValue(v reflect.Value, indent int) string {
	switch {
	case hasFields(v) && !empty(v):
		return "\n" + blockFields(v, indent+2)
	case v.Kind() == reflect.Slice && v.Len() > 0 && (v.Type().Elem().Kind() == reflect.Struct || indent == 0):
		return "\n" + blockItems(v, indent+2)
	}
	return " " + inline(v)
}

func hasFields(v reflect.Value) bool { return v.Kind() == reflect.Struct || v.Kind() == reflect.Map }

func blockFields(v reflect.Value, indent int) string {
	var lines []string
	for _, f := range filled(v) {
		lines = append(lines, blockField(f.name, f.of(v), indent))
	}
	return strings.Join(lines, "\n")
}

func blockItems(list reflect.Value, indent int) string {
	var lines []string
	for i := range list.Len() {
		lines = append(lines, blockItem(list.Index(i), indent))
	}
	return strings.Join(lines, "\n")
}

func blockItem(v reflect.Value, indent int) string {
	text := inline(v)
	if strings.HasPrefix(text, "{") && text != "{}" {
		text = strings.TrimLeft(blockFields(v, indent+2), " ")
	}
	return strings.Repeat(" ", indent) + "- " + text
}

type cvEditor struct {
	src     string
	eol     string
	lines   []int
	splices []cvSplice
	err     error
}

type cvSplice struct {
	from, to int
	text     string
}

const (
	cvLineBreaks    = "\r\n\u0085\u2028\u2029"
	cvByteOrderMark = '\ufeff'
	cvAlikeEnough   = 0.6
)

var (
	cvLineBreak    = regexp.MustCompile(`\r\n|[` + cvLineBreaks + `]`)
	cvProperty     = regexp.MustCompile(`^[&!]\S*[ \t]*`)
	cvDoubleQuoted = regexp.MustCompile(`(?s)^"(?:[^"\\]|\\.)*"`)
	cvSingleQuoted = regexp.MustCompile(`^'(?:[^']|'')*'`)
	cvBlockMarks   = regexp.MustCompile(`^[|>][-+0-9]*`)
	cvFoldedBreaks = regexp.MustCompile(`\n+`)
	cvCommentedOut = regexp.MustCompile(`^\s*#+\s*-(\s|$)`)
	cvCommentedOn  = regexp.MustCompile(`^\s*#+\s\s+\S`)
)

func newCVEditor(src string) *cvEditor {
	e := &cvEditor{src: src, eol: "\n", lines: []int{0}}
	if strings.Contains(src, "\r\n") {
		e.eol = "\r\n"
	}
	for _, at := range cvLineBreak.FindAllStringIndex(src, -1) {
		e.lines = append(e.lines, at[1])
	}
	return e
}

func (e *cvEditor) splice(from, to int, text string) {
	e.splices = append(e.splices, cvSplice{from, to, text})
}

func (e *cvEditor) insert(at int, text string) {
	e.splice(at, at, strings.ReplaceAll(text, "\n", e.eol))
}

func (e *cvEditor) replace(n *yaml.Node, text string) {
	from, to := e.start(n), e.end(n)
	if n.Style&(yaml.LiteralStyle|yaml.FoldedStyle) != 0 {
		e.splice(e.lineEnd(e.line(from)), to, "")
		to = from + len(cvBlockMarks.FindString(e.src[from:]))
	}
	if from == to {
		text = " " + text
	}
	e.splice(from, to, text)
}

func (e *cvEditor) take(from, to int) string {
	var inside, outside []cvSplice
	for _, s := range e.splices {
		if s.from >= from && s.to <= to {
			inside = append(inside, s)
		} else {
			outside = append(outside, s)
		}
	}
	e.splices = outside
	slices.SortStableFunc(inside, func(a, b cvSplice) int { return cmp.Or(a.from-b.from, a.to-b.to) })
	var out strings.Builder
	for _, s := range inside {
		out.WriteString(e.src[from:s.from] + s.text)
		from = s.to
	}
	return out.String() + e.src[from:to]
}

func (e *cvEditor) line(at int) int {
	next, _ := slices.BinarySearch(e.lines, at+1)
	return next - 1
}

func (e *cvEditor) lineText(line int) string {
	return strings.TrimRight(e.src[e.lines[line]:e.lines[line+1]], cvLineBreaks)
}

func (e *cvEditor) lineTexts(from, to int) []string {
	var texts []string
	for line := from; line < to; line++ {
		texts = append(texts, e.lineText(line))
	}
	return texts
}

func (e *cvEditor) lineEnd(line int) int { return e.lines[line] + len(e.lineText(line)) }

func blank(line string) bool   { return strings.TrimSpace(line) == "" }
func comment(line string) bool { return strings.HasPrefix(strings.TrimSpace(line), "#") }
func indentOf(line string) int { return len(line) - len(strings.TrimLeft(line, " ")) }

func (e *cvEditor) start(n *yaml.Node) int {
	at := e.lines[n.Line-1]
	for range n.Column - 1 {
		_, width := utf8.DecodeRuneInString(e.src[at:])
		at += width
	}
	if n.Kind != yaml.AliasNode {
		for cvProperty.MatchString(e.src[at:]) {
			at += len(cvProperty.FindString(e.src[at:]))
		}
	}
	return at
}

func (e *cvEditor) end(n *yaml.Node) int {
	at := e.start(n)
	bracketed := n.Style&yaml.FlowStyle != 0 && strings.ContainsAny(e.src[at:at+1], "[{")
	if len(n.Content) > 0 {
		at = e.end(n.Content[len(n.Content)-1])
	} else if bracketed {
		at++
	}
	switch {
	case bracketed:
		for {
			at += len(e.src[at:]) - len(strings.TrimLeft(e.src[at:], ", \t"+cvLineBreaks))
			if e.src[at] != '#' {
				return at + 1
			}
			at = e.lineEnd(e.line(at))
		}
	case n.Kind == yaml.AliasNode:
		return at + 1 + len(n.Value)
	case n.Style&yaml.DoubleQuotedStyle != 0:
		return at + len(cvDoubleQuoted.FindString(e.src[at:]))
	case n.Style&yaml.SingleQuotedStyle != 0:
		return at + len(cvSingleQuoted.FindString(e.src[at:]))
	case n.Style&(yaml.LiteralStyle|yaml.FoldedStyle) != 0:
		return e.lineEnd(e.line(e.afterWords(e.lineEnd(e.line(at)), n.Value)))
	}
	return e.afterWords(at, n.Value)
}

func (e *cvEditor) afterWords(at int, text string) int {
	for _, word := range strings.Fields(text) {
		at += strings.Index(e.src[at:], word) + len(word)
	}
	return at
}

func (e *cvEditor) afterColon(key *yaml.Node) int {
	at := e.end(key)
	return at + strings.IndexByte(e.src[at:], ':') + 1
}

func (e *cvEditor) lastLine(n *yaml.Node, indent int) int {
	last := e.line(e.end(n))
	for next := last + 1; next < len(e.lines)-1; next++ {
		text := e.lineText(next)
		switch {
		case blank(text):
		case comment(text) && indentOf(text) > indent:
			last = next
		default:
			return last
		}
	}
	return last
}

func (e *cvEditor) value(n *yaml.Node, was, want reflect.Value, oneLine bool) {
	bullet, isBullet := want.Interface().(Bullet)
	switch {
	case isBullet && n.Kind == yaml.ScalarNode:
		e.plainBullet(n, was.Interface().(Bullet), bullet)
	case isBullet && e.losesSkills(n, was.Interface().(Bullet), bullet):
		e.bulletWithoutSkills(n, was.Interface().(Bullet), bullet)
	case n.Kind == yaml.MappingNode && len(n.Content) > 0 && hasFields(want):
		e.mapping(n, was, want)
	case n.Kind == yaml.SequenceNode && want.Kind() == reflect.Slice:
		e.flowList(n, want)
	case len(n.Content) > 0:
		e.fail(n)
	case n.Kind == yaml.ScalarNode && n.Tag != "!!null" && want.Kind() == reflect.String && !oneLine:
		e.rewrite(n, want.String())
	default:
		e.replace(n, inline(want))
	}
}

func (e *cvEditor) fail(n *yaml.Node) {
	e.err = cmp.Or(e.err, fmt.Errorf("line %d has a value the editor cannot change: fix it in the file first", n.Line))
}

func (e *cvEditor) mapping(n *yaml.Node, was, want reflect.Value) {
	flow := n.Style&yaml.FlowStyle != 0
	indent := n.Content[0].Column - 1
	changed := slices.DeleteFunc(fieldsOf(want), func(f cvField) bool { return same(f.of(was), f.of(want)) })
	for _, f := range changed {
		key, value := lookup(n, f.name)
		if key == nil || f.omitEmpty && empty(f.of(want)) && e.drop(key, value) {
			continue
		}
		e.field(key, value, f.of(was), f.of(want), flow)
	}
	above := n.Content[len(n.Content)-1]
	for _, f := range fieldsOf(want) {
		key, value := lookup(n, f.name)
		switch {
		case key != nil:
			above = value
		case !slices.Contains(changed, f):
		case flow:
			e.insert(e.end(above), ", "+f.name+": "+inline(f.of(want)))
		default:
			added := "\n" + blockField(f.name, f.of(want), indent)
			if indent == 0 {
				added = "\n" + added
			}
			e.insert(e.lineEnd(e.lastLine(above, indent)), added)
		}
	}
}

func (e *cvEditor) drop(key, value *yaml.Node) bool {
	from, to := e.start(key), e.end(value)
	line := e.line(from)
	if strings.TrimSpace(e.lineText(line)) == e.src[from:to] {
		e.splice(e.lines[line], e.lines[line+1], "")
		return true
	}
	before := strings.TrimRight(e.src[e.lines[line]:from], " ")
	if strings.HasSuffix(before, ",") {
		e.splice(e.lines[line]+len(before)-1, to, "")
		return true
	}
	return false
}

func lookup(mapping *yaml.Node, name string) (key, value *yaml.Node) {
	for i := 0; i < len(mapping.Content); i += 2 {
		if mapping.Content[i].Value == name {
			return mapping.Content[i], mapping.Content[i+1]
		}
	}
	return nil, nil
}

func (e *cvEditor) field(key, n *yaml.Node, was, want reflect.Value, flow bool) {
	below := blockValue(want, key.Column-1)
	switch {
	case flow:
		e.value(n, was, want, true)
	case want.Kind() == reflect.Slice && n.Kind == yaml.SequenceNode && n.Style&yaml.FlowStyle == 0:
		e.blockList(key, n, want)
	case len(n.Content) == 0 && strings.HasPrefix(below, "\n") && !strings.Contains(e.src[e.start(n):e.end(n)], "#"):
		e.splice(e.afterColon(key), e.end(n), "")
		e.insert(e.lineEnd(e.line(e.end(n))), below)
	default:
		e.value(n, was, want, false)
	}
}

func (e *cvEditor) rewrite(n *yaml.Node, text string) {
	styled := strconv.Quote(text)
	switch {
	case text == "" || strings.ContainsRune(text, cvByteOrderMark):
	case n.Style&yaml.SingleQuotedStyle != 0:
		styled = "'" + strings.ReplaceAll(text, "'", "''") + "'"
	case n.Style&(yaml.LiteralStyle|yaml.FoldedStyle) != 0:
		if marks, lines := e.blockText(n, text); readsAs(marks+lines, text) {
			e.replace(n, marks)
			e.insert(e.lineEnd(e.line(e.start(n))), lines)
			return
		}
	case n.Style&yaml.DoubleQuotedStyle == 0:
		if plain, err := yaml.Marshal(text); err == nil && string(plain) == text+"\n" {
			styled = text
		}
	}
	if !readsAs(styled, text) {
		styled = strconv.Quote(text)
	}
	e.replace(n, styled)
}

func readsAs(source, text string) bool {
	var got string
	return yaml.Unmarshal([]byte(source+"\n"), &got) == nil && got == text
}

func (e *cvEditor) blockText(n *yaml.Node, text string) (marks, lines string) {
	indent, width := "", 80
	for _, line := range e.lineTexts(e.line(e.start(n))+1, e.line(e.end(n))+1) {
		if indent == "" {
			indent = line[:indentOf(line)]
		}
		width = max(width, utf8.RuneCountInString(line))
	}
	marks = e.src[e.start(n):][:1]
	body, closed := strings.CutSuffix(text, "\n")
	if !closed {
		marks += "-"
	}
	folded := n.Style&yaml.FoldedStyle != 0
	if folded {
		body = cvFoldedBreaks.ReplaceAllString(body, "$0\n")
	}
	for _, line := range strings.Split(body, "\n") {
		parts := []string{line}
		if folded {
			parts = wrap(line, width-len(indent))
		}
		for _, part := range parts {
			lines += "\n" + strings.TrimRight(indent+part, " ")
		}
	}
	return marks, lines
}

func wrap(line string, width int) []string {
	words := strings.Split(line, " ")
	lines := []string{words[0]}
	for _, word := range words[1:] {
		last := &lines[len(lines)-1]
		if utf8.RuneCountInString(*last+" "+word) > width {
			lines = append(lines, word)
		} else {
			*last += " " + word
		}
	}
	return lines
}

func (e *cvEditor) plainBullet(n *yaml.Node, was, want Bullet) {
	first, last := e.line(e.start(n)), e.line(e.end(n))
	gainsSkills := len(want.Skills) > 0
	switch {
	case want.Text != was.Text && gainsSkills:
		e.replace(n, strconv.Quote(want.Text))
	case want.Text != was.Text:
		e.rewrite(n, want.Text)
	case gainsSkills:
		for line := first + 1; line <= last; line++ {
			if !blank(e.lineText(line)) {
				e.insert(e.lines[line], "  ")
			}
		}
	}
	if gainsSkills {
		e.insert(e.start(n), "text: ")
		e.insert(e.lineEnd(last), "\n"+blockField("skills", reflect.ValueOf(want.Skills), n.Column-1))
	}
}

func (e *cvEditor) losesSkills(n *yaml.Node, was, want Bullet) bool {
	if len(was.Skills) == 0 || len(want.Skills) > 0 || n.Kind != yaml.MappingNode || len(n.Content) != 4 {
		return false
	}
	key, text := n.Content[0], n.Content[1]
	return key.Value == "text" && text.Kind == yaml.ScalarNode && text.Tag != "!!null" &&
		(n.Style&yaml.FlowStyle == 0 || !strings.Contains(e.src[e.end(text):e.end(n)], "#"))
}

func (e *cvEditor) bulletWithoutSkills(n *yaml.Node, was, want Bullet) {
	text, skills, list := n.Content[1], n.Content[2], n.Content[3]
	flow := n.Style&yaml.FlowStyle != 0
	if want.Text != was.Text {
		e.value(text, reflect.ValueOf(was.Text), reflect.ValueOf(want.Text), flow)
	}
	if flow {
		e.splice(e.start(n), e.start(text), "")
		e.splice(e.end(text), e.end(n), "")
		return
	}
	e.splice(e.start(n.Content[0]), e.start(text), "")
	e.splice(e.lineEnd(e.line(e.start(skills))-1), e.lineEnd(e.line(e.end(list))), "")
}

func readable(n *yaml.Node, list reflect.Type) (nodes []*yaml.Node, values []reflect.Value) {
	for _, item := range n.Content {
		alone := reflect.New(list)
		(&yaml.Node{Kind: yaml.SequenceNode, Content: []*yaml.Node{item}}).Decode(alone.Interface())
		if alone.Elem().Len() == 1 {
			nodes, values = append(nodes, item), append(values, alone.Elem().Index(0))
		}
	}
	return nodes, values
}

func (e *cvEditor) flowList(n *yaml.Node, want reflect.Value) {
	nodes, have := readable(n, want.Type())
	if len(nodes) != len(n.Content) {
		e.fail(n)
		return
	}
	if want.Len() == 0 && !strings.Contains(e.between(nodes, e.start(n), e.end(n)), "#") {
		e.replace(n, "[]")
		return
	}
	shorter, head, tail := min(len(have), want.Len()), 0, 0
	for head < shorter && same(have[head], want.Index(head)) {
		head++
	}
	for tail < shorter-head && same(have[len(have)-1-tail], want.Index(want.Len()-1-tail)) {
		tail++
	}
	var texts []string
	for i := head; i < want.Len()-tail; i++ {
		text := inline(want.Index(i))
		if old := slices.IndexFunc(have, func(v reflect.Value) bool { return same(v, want.Index(i)) }); old >= 0 {
			text = e.src[e.start(nodes[old]):e.end(nodes[old])]
		}
		texts = append(texts, text)
	}
	left, from := nodes[head:len(nodes)-tail], pair(have, want)
	for len(left) > 0 && len(texts) > 0 {
		if from[head] == head && left[0].Kind == yaml.MappingNode && strings.Contains(e.src[e.start(left[0]):e.end(left[0])], "#") {
			e.value(left[0], have[head], want.Index(head), true)
		} else {
			e.replace(left[0], texts[0])
		}
		head, left, texts = head+1, left[1:], texts[1:]
	}
	switch {
	case len(left) > 0:
		e.removeFromFlow(nodes, head, head+len(left))
	case len(texts) > 0 && head > 0:
		e.insert(e.end(nodes[head-1]), ", "+strings.Join(texts, ", "))
	case len(texts) > 0 && len(nodes) > 0:
		e.insert(e.start(nodes[0]), strings.Join(texts, ", ")+", ")
	case len(texts) > 0:
		e.insert(e.start(n)+1, strings.Join(texts, ", "))
	}
}

func (e *cvEditor) removeFromFlow(nodes []*yaml.Node, first, after int) {
	from, to := e.start(nodes[first]), e.end(nodes[after-1])
	if first > 0 {
		from = e.end(nodes[first-1])
	} else if after < len(nodes) {
		to = e.start(nodes[after])
	}
	removed := nodes[first:after]
	if len(removed) < len(nodes) && !strings.Contains(e.between(removed, from, to), "#") {
		e.splice(from, to, "")
		return
	}
	for _, n := range removed {
		end := e.end(n)
		if rest := strings.TrimLeft(e.src[end:], " \t"+cvLineBreaks); rest[0] == ',' {
			end = len(e.src) - len(rest) + 1
		}
		e.splice(e.start(n), end, "")
	}
}

func (e *cvEditor) between(nodes []*yaml.Node, from, to int) string {
	var text strings.Builder
	for _, n := range nodes {
		text.WriteString(e.src[from:e.start(n)])
		from = e.end(n)
	}
	return text.String() + e.src[from:to]
}

type cvItem struct {
	loose    []string
	comments []string
	text     string
}

func (e *cvEditor) blockList(key, n *yaml.Node, want reflect.Value) {
	nodes, have := readable(n, want.Type())
	if want.Len() == 0 && len(nodes) != len(n.Content) {
		e.fail(n)
		return
	}
	from := pair(have, want)
	inPlace := len(have) == want.Len()
	for i, old := range from {
		if old >= 0 && !same(have[old], want.Index(i)) {
			e.value(nodes[old], have[old], want.Index(i), false)
		}
		inPlace = inPlace && old == i
	}
	if inPlace {
		return
	}
	indent := indentOf(e.lineText(e.dashLine(n.Content[0])))
	top := e.line(e.start(key))
	items, bottom := e.items(nodes, top, indent)
	added := func(i int) string {
		return strings.ReplaceAll(blockItem(want.Index(i), indent), "\n", e.eol)
	}
	var lines strings.Builder
	for _, line := range arrange(items, from, added) {
		lines.WriteString(e.eol + line)
	}
	if want.Len() == 0 {
		e.insert(e.afterColon(key), " []")
	}
	e.splice(e.lineEnd(top), e.lineEnd(bottom), lines.String())
}

func (e *cvEditor) items(nodes []*yaml.Node, bottom, indent int) ([]cvItem, int) {
	var items []cvItem
	for _, n := range nodes {
		dash := e.dashLine(n)
		own := e.ownComments(dash, bottom+1)
		loose := e.lineTexts(bottom+1, own)
		bottom = e.lastLine(n, indent)
		items = append(items, cvItem{loose, e.lineTexts(own, dash), e.take(e.lines[dash], e.lineEnd(bottom))})
	}
	return items, bottom
}

func (e *cvEditor) dashLine(item *yaml.Node) int {
	line := e.line(e.start(item))
	for !strings.HasPrefix(strings.TrimSpace(e.lineText(line)), "-") {
		line--
	}
	return line
}

func (e *cvEditor) ownComments(dash, floor int) int {
	first := dash
	for first > floor && comment(e.lineText(first-1)) {
		first--
	}
	commentedOut := false
	for line := first; line < dash; line++ {
		text := e.lineText(line)
		commentedOut = cvCommentedOut.MatchString(text) || commentedOut && cvCommentedOn.MatchString(text)
		if commentedOut {
			first = line + 1
		}
	}
	return first
}

func arrange(items []cvItem, from []int, added func(int) string) []string {
	kept, still := make([]bool, len(items)), unmoved(from, len(items))
	for _, old := range from {
		if old >= 0 {
			kept[old] = true
		}
	}
	spaced := len(items) > 1
	for i := 1; i < len(items); i++ {
		spaced = spaced && slices.ContainsFunc(items[i].loose, blank)
	}

	var out []string
	next := 0
	passNext := func() {
		loose := items[next].loose
		if next > 0 && !still[next-1] && (len(out) == 0 || blank(out[len(out)-1])) {
			for len(loose) > 0 && blank(loose[0]) {
				loose = loose[1:]
			}
		}
		out = append(out, loose...)
		if !kept[next] && opensGroup(items, kept, next) {
			out = append(out, items[next].comments...)
		}
		next++
	}
	if len(items) > 0 {
		passNext()
	}
	written := len(out)
	for i, old := range from {
		for old >= 0 && still[old] && next <= old {
			passNext()
		}
		if i > 0 && spaced && !slices.ContainsFunc(out[written:], blank) {
			out = append(out, "")
		}
		if old >= 0 {
			out = append(append(out, items[old].comments...), items[old].text)
		} else {
			out = append(out, added(i))
		}
		written = len(out)
	}
	for next < len(items) {
		passNext()
	}
	if len(items) > 0 && !still[len(items)-1] {
		for len(out) > 0 && blank(out[len(out)-1]) {
			out = out[:len(out)-1]
		}
	}
	return out
}

func opensGroup(items []cvItem, kept []bool, first int) bool {
	loose := items[first].loose
	if len(loose) == 0 {
		return first == 0 && slices.Contains(kept, true)
	}
	if !blank(loose[len(loose)-1]) {
		return false
	}
	for next := first + 1; next < len(items) && !slices.ContainsFunc(items[next].loose, blank); next++ {
		if kept[next] {
			return true
		}
	}
	return false
}

func unmoved(from []int, count int) []bool {
	length, previous, last := make([]int, len(from)), make([]int, len(from)), -1
	for i, old := range from {
		previous[i] = -1
		if old < 0 {
			continue
		}
		for j := range i {
			if from[j] >= 0 && from[j] < old && length[j] > length[i] {
				length[i], previous[i] = length[j], j
			}
		}
		length[i]++
		if last < 0 || length[i] > length[last] {
			last = i
		}
	}
	still := make([]bool, count)
	for ; last >= 0; last = previous[last] {
		still[from[last]] = true
	}
	return still
}

func pair(have []reflect.Value, want reflect.Value) []int {
	from, taken := slices.Repeat([]int{-1}, want.Len()), make([]bool, len(have))
	for i := range from {
		for old := range have {
			if from[i] < 0 && !taken[old] && same(have[old], want.Index(i)) {
				from[i], taken[old] = old, true
			}
		}
	}
	for {
		best, bestNew, bestOld := 0.0, -1, -1
		for i := range from {
			for old := range have {
				if from[i] >= 0 || taken[old] {
					continue
				}
				if score := likeness(have[old], want.Index(i)); score > best {
					best, bestNew, bestOld = score, i, old
				}
			}
		}
		if bestNew < 0 {
			break
		}
		from[bestNew], taken[bestOld] = bestOld, true
	}
	previous := -1
	for i := range from {
		for _, old := range []int{previous + 1, i} {
			if from[i] < 0 && old < len(have) && !taken[old] {
				from[i], taken[old] = old, true
			}
		}
		if from[i] >= 0 {
			previous = from[i]
		}
	}
	return from
}

func likeness(a, b reflect.Value) float64 {
	left, right, common := words(a), words(b), 0.0
	shorter, total := min(len(left), len(right)), len(left)+len(right)
	for _, word := range left {
		if i := slices.Index(right, word); i >= 0 {
			right = slices.Delete(right, i, i+1)
			common++
		}
	}
	if a.Kind() == reflect.Struct {
		name := cvFields(a.Type())[0].at
		if !empty(a.Field(name)) && same(a.Field(name), b.Field(name)) {
			return 1 + common/float64(total)
		}
	}
	if common == 0 || common/float64(shorter) < cvAlikeEnough {
		return 0
	}
	return common / float64(total)
}

func words(v reflect.Value) []string {
	var all []string
	switch v.Kind() {
	case reflect.Struct:
		for _, f := range filled(v) {
			all = append(all, words(v.Field(f.at))...)
		}
	case reflect.Slice:
		for i := range v.Len() {
			all = append(all, words(v.Index(i))...)
		}
	default:
		all = strings.Fields(fmt.Sprint(v))
	}
	return all
}
