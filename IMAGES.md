# Nova image generation

Overlay for Nova AI, with or without the previous vision patch. Use on a clean feature checkout. Extract over the project root. Matching files are replaced. No workflow file is overwritten.

## GitHub Actions

Add OPENAI_API_KEY as a repository Actions secret with access to GPT Image 2. For a trusted feature push only, add the following line inside the env block alongside PREVIEW_GROQ_KEY on the step running bash scripts/preview.sh start in .github/workflows/ci.yml.

    OPENAI_API_KEY: ${{ secrets.OPENAI_API_KEY }}

Keep the same indentation as PREVIEW_GROQ_KEY. Never paste a real key into YAML or chat. Keep the key out of the browser, Docker build, and pull-request jobs. For local Compose, put the key in your untracked .env and use the compose.nova.yaml override. If unset, regular chat and vision still work and generation returns a configuration error.

## Usage and billing

Choose Create image, pick an aspect ratio and describe your image. On narrow screens use the picture icon. Send creates one low-quality draft with gpt-image-2. Only the current prompt goes to OpenAI. No image edits or automatic generation in ordinary chat. Reuse prompt puts the description back into the composer for editing before another paid call. Turn off image mode to attach a picture for analysis through Groq.

The server allows five attempts total per UTC day per database, including failed provider requests. Each new temporary preview has its own database and starts fresh. This limit does not cap your provider bill across runs. Use a dedicated project and monitor API spending. Requests may continue after closing a tab. Check your history and usage before retrying.

PNG output and prompt are stored in the chat database. Images require the owning account. Delete the chat to delete its stored images. Download images before the temporary K3s workspace expires. Compose with PostgreSQL retains the data. Existing Groq request and cost panels exclude OpenAI image generation.
