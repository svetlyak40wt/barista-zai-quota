# barista-zai-quota

A [Barista](https://40ants.com/barista/) plugin that shows your [Z.AI](https://z.ai) Coding Plan token quota directly in the macOS menu bar.

Two colored bars indicate usage at a glance:

| Bar | Meaning |
|-----|---------|
| Left | 5-hour rolling window quota |
| Right | Weekly quota |

Colors shift from **green** (<50%) to **orange** (<80%) to **red** (≥80%). Click the icon for exact percentages and reset times.

![](images/zai-quota.png)

## Setup

### 1. Save your API token

Create a file with your Z.AI bearer token:

```bash
echo -n "YOUR_TOKEN_HERE" > ~/.config/zai
chmod 600 ~/.config/zai
```

### 2. Install the plugin

Symlink the plugin into Barista's plugins directory:

```bash
mkdir -p ~/.config/barista/plugins
ln -s "$(pwd)/zai-quota.lisp" ~/.config/barista/plugins/zai-quota.lisp
```

### 3. Enable

Restart Barista (or launch it). Click the Barista system icon → **Plugins** → enable **ZAI-Quota**. The quota bars appear in the menu bar within a few seconds.

## Requirements

- [Barista](https://40ants.com/barista/) running on macOS
- A Z.AI Coding Plan account

## License

Unlicense / Public Domain
