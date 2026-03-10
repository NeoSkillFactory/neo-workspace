# py2py3-converter

![ClawHub](https://img.shields.io/badge/ClawHub-Published-green) ![Audit](https://img.shields.io/badge/audit%3A%20PASS-brightgreen) ![License](https://img.shields.io/badge/license-MIT-blue) ![OpenClaw](https://img.shields.io/badge/OpenClaw-skill-orange)

> Automatically converts legacy Python 2 code to Python 3 with compatibility checks and test generation.

## Features

- Converts 13+ common Python 2 patterns to Python 3 equivalents
- Generates detailed compatibility reports with errors, warnings, and info
- Auto-generates pytest test files for converted code
- Handles edge cases like `print >> stderr`, trailing commas, and `__future__` imports
- Remaps legacy module imports (`urllib2`, `ConfigParser`, `cPickle`, etc.)

## Usage

### Convert a file

```bash
node scripts/cli.js convert --input legacy_script.py --output modern_script.py
```

### Convert from stdin

```bash
cat legacy_script.py | node scripts/cli.js convert > modern_script.py
```

### Convert and generate tests

```bash
node scripts/cli.js convert --input legacy_script.py --output modern_script.py --generate-tests
```

### Check compatibility without converting

```bash
node scripts/cli.js check --input legacy_script.py
```

### Example

Given a Python 2 file:

```python
print "Hello, world!"
name = raw_input("Enter name: ")
for i in xrange(10):
    if mydict.has_key(name):
        print name
```

The converter produces:

```python
print("Hello, world!")
name = input("Enter name: ")
for i in range(10):
    if name in mydict:
        print(name)
```

## Exit Codes

| Code | Meaning |
|------|---------|
| 0    | Conversion successful, no errors |
| 1    | Conversion completed with warnings |
| 2    | Conversion failed or input error |

## OpenClaw Marketplace

This skill is available on [ClawHub](https://clawhub.ai) -- the OpenClaw skill marketplace.
Install it in any OpenClaw agent workspace with:

```bash
clawhub install py2py3-converter
```

## License

MIT (c) NeoSkillFactory
