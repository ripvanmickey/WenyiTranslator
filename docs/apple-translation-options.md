# Apple Translation Options

Apple translation uses the system translation service.

## Apple Translation

In **Settings > General > Apple translation**, choose **Realtime** (the default) or **Quality first**. Quality first requests Apple's higher-fidelity strategy where available and may take longer. System support and language-pair availability determine which model Apple uses; selecting it does not confirm Apple Intelligence model use or better translation.

These controls require macOS 26.4 or later and apply only to workflows using Apple text translation. Earlier supported systems continue using the existing realtime translation path. When a quality-first request fails, AirTranslate retries with realtime translation and uses that strategy for the same language pair until the app restarts.

Under **Keep these terms unchanged**, enter one product name or technical term per line. The list supports up to 100 unique terms, 80 characters per term, and 8,000 characters overall. Overlong terms are excluded. Terms are stored locally in app preferences. This is spelling preservation during translation, not speech-recognition correction.

If Apple changes a registered term, AirTranslate keeps the affected segment in its original language rather than displaying or speaking that invalid translation. Remove the term from the list if full translation is more useful for that segment.

## Floating-only Workflow

Choose the floating mode control, then **Floating only** to start an idle session or resume a paused session. AirTranslate minimizes the main window only after capture starts. If startup fails, the main controls remain available. The menu bar and app menus provide capture controls while the overlay itself remains text-only.

Choosing the combined main-and-floating view does not itself start a new capture. The previous-caption block can show up to two lines for eight seconds while the current caption advances. Reduce Motion is respected.
