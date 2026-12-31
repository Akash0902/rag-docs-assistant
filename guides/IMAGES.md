# Nova image generation

Image generation is optional. CI already passes OPENAI_API_KEY to the server. Leave it unset to keep generation disabled. Local Compose reads the key from the private .env file when the Nova override is used.

## Usage and billing

Choose Create image, pick an aspect ratio and describe your image. On narrow screens use the picture icon. Send creates one low-quality draft with gpt-image-2. Only the current prompt goes to OpenAI. No image edits or automatic generation in ordinary chat. Reuse prompt puts the description back into the composer for editing before another paid call. Turn off image mode to attach a picture for analysis through Groq.

The server allows five attempts total per UTC day per database, including failed provider requests. Each new temporary preview has its own database and starts fresh. This limit does not cap your provider bill across runs. Use a dedicated project and monitor API spending. Requests may continue after closing a tab. Check your history and usage before retrying.

PNG output and prompt are stored in the chat database. Images require the owning account. Delete the chat to delete its stored images. Download images before the temporary K3s workspace expires. Compose with PostgreSQL retains the data. Existing Groq request and cost panels exclude OpenAI image generation.
