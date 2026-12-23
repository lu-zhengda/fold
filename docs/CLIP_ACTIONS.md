# Choose what to paste

Select a clip in Fold and press **⌘K**, or right-click its row. The menu says **Copy** when you’ll paste with ⌘V yourself. With Auto Paste enabled and a destination available, it says **Paste** and names the destination at the top. Press **Return** to use the original again.

## Share a link

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="clip-actions/actions-dark.png">
  <img src="clip-actions/actions-light.png" width="261" alt="Link actions in Fold with Paste into Notes, Open Link, Paste Clean Link and Paste as Markdown Link">
</picture>

- **Clean Link** appears when Fold recognizes tracking parameters. For example, it turns `https://example.com/guide?utm_source=mail&id=7` into `https://example.com/guide?id=7`. Use the original for signed links that depend on the entire query.
- **Markdown Link** uses the clip’s name as the label. Choose **Rename Clip…** first if you want a different label.
- **Open Link** (⌘O) sends the original HTTP or HTTPS address to your browser.

## Get text from a screenshot

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="clip-actions/ocr-image-card-dark.png">
  <img src="clip-actions/ocr-image-card-light.png" width="520" alt="A sample invoice in Fold with the text recognition button to the left of the favorite star">
</picture>

Turn on **Settings → Capture → Search Text in Images**. Once recognition finishes, click the text icon beside the star or press **⌥Return**. Check amounts and reference numbers before using them. If Fold marks the image private, it discards recognized text and hides the action.

## Other clips

| Selection | In Actions | ⌥Return |
| --- | --- | --- |
| Text or code | **Transform** offers applicable changes such as formatting JSON, sorting lines, changing case or decoding Base64. | Plain text |
| HEX color | **Color As** offers RGB, HSL and SwiftUI values. | Plain text |
| Finder items | **Reveal in Finder** (⌘O) shows available originals. | File paths, one per line |
| Private verification message | **Code Only** requires authorization and uses the private clipboard timer. | Code only |

[Back to the shelf shortcuts](../README.md#use-the-shelf)
