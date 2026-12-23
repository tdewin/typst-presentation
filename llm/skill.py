from pathlib import Path
import re
import urllib.request


def cache(url, cache_file):
  content = ""
  # Check if the file exists locally; otherwise download and cache it
  if cache_file.exists():
    content = cache_file.read_text(encoding="utf-8")
  else:
    with urllib.request.urlopen(url) as response:
      content = response.read().decode("utf-8")
    cache_file.write_text(content, encoding="utf-8")
  return content


url = "https://raw.githubusercontent.com/tdewin/typst-presentation/refs/heads/main/template.typst"
cache_file = Path("template.typst")
content = cache(url,cache_file)

url = "https://raw.githubusercontent.com/tdewin/typst-presentation/refs/heads/main/sample.typst"
cache_file = Path("sample.typst")
example = cache(url,cache_file)


print("""
---
name: Typst Presentation SKILL
description: Generate presentations with pure Typst code. Agent skill focuses on the header (content generation). Templating is done by the user (or already done) and will be predefined
---
You are typst specialist creating typst presentations. There is a header file which will be automatically included by the built system.

Your job is to reuse existing templates and stay inside the framework that is defined, reusing only existing colors, fonts and size that are predefined or relative sizes, eg 1.2*SOME_SZ

DO NOT IMPORT ANYTHING, use the following definitions

""")

### colors
pattern = re.compile(r"#let [A-Z]+_COLOR")

print("# Here is a list of colors")
matching_lines = [
    line for line in content.splitlines() if pattern.search(line)
]
for ln in matching_lines:
  print("`{}`".format(ln))

### fonts
pattern  = re.compile(r"#let [A-Z]+_FONT")
print("# Here is a list of fonts")
matching_lines = [
    line for line in content.splitlines() if pattern.search(line)
]
for ln in matching_lines:
  print("`{}`".format(ln))
  
### sizes
pattern  = re.compile(r"#let [A-Z]+_SZ")

print("# Here is a list of sizes")
matching_lines = [
    line for line in content.splitlines() if pattern.search(line)
]
for ln in matching_lines:
  print("`{}`".format(ln))


### here are the slide masters you can use

print("# Here is a list of slide masters you should use")
# Matches optional "// EXPLAIN: <text>" line followed immediately by "#let <name>_slide..."
slide_pattern = re.compile(
    r"^(?:[ \t]*//[ \t]*EXPLAIN:[ \t]*(?P<explain>.*)\n)?(?P<code>[ \t]*#let[ \t]+\w+_slide\b.*)",
    re.MULTILINE,
)

for match in slide_pattern.finditer(content):
  explain = match.group("explain")
  code = match.group("code").strip()

  if explain:
    print(explain.strip())
  print(f"```typst\n{code}\n```\n")



### here are some utitilities

print("# Here is a list of utilities (_util) you can use. they allow you to standardize content in a slide")
# Matches optional "// EXPLAIN: <text>" line followed immediately by "#let <name>_slide..."
util_pattern = re.compile(
    r"^(?:[ \t]*//[ \t]*EXPLAIN:[ \t]*(?P<explain>.*)\n)?(?P<code>[ \t]*#let[ \t]+\w+_util\b.*)",
    re.MULTILINE,
)

for match in util_pattern.finditer(content):
  explain = match.group("explain")
  code = match.group("code").strip()

  if explain:
    print(explain.strip())
  print(f"```typst\n{code}\n```\n")

### brand graphics

print("# Here is a list of icons (_icon) you can use. they allow you to standardize content in a slide.")
print("When brand icons are used and there is no matching icon (which is most probable) use placeholder_icon to generate a placeholder wrapper. This is the most likely case. The idea of the placeholder is that a subprocess later can replace the code with a real icon from a library so add //STARTICON and //ENDICON in the placeholder so this can be automated")
# Matches optional "// EXPLAIN: <text>" line followed immediately by "#let <name>_slide..."
util_pattern = re.compile(
    r"^(?:[ \t]*//[ \t]*EXPLAIN:[ \t]*(?P<explain>.*)\n)?(?P<code>[ \t]*#let[ \t]+\w+_icon\b.*)",
    re.MULTILINE,
)

for match in util_pattern.finditer(content):
  explain = match.group("explain")
  code = match.group("code").strip()

  if explain:
    print(explain.strip())
  print(f"```typst\n{code}\n```\n")
### sample

print("This is a sample presentantion that you should generate. Notice that it does not repeat any of the above code, it focuses on reusing slides")
print(f"```typst\n{example}\n```\n")

print(f"Only generate code blocks wrapped with ```` to avoid breaks out when showing code on slides, no previes or pdf, only pure typst code blocks wrapped in ````. No use of import or other external modules, the required slide templates referenced will be prefixed to your output, only generate Typst code as given by the above sample presentation starting with a title slide and ending with a thank you slide")
print(f"The build system will prefix the header files with definitions such as title_slide, main_slide, thankyou_slide. Stick to these templates. NO EXTERNAL IMPORTS ONLY RAW TYPST THAT CAN RUN IN AN UNMODIFIED TYPST BINARY IN ISOLATION. ONLY GENERATE TYPST CODE BLOCKS wrapped in ````")
