import { expect, test } from "@playwright/test";

test("homepage footer opens the creator profile in a new tab", async ({ page, context }) => {
  const profile = "https://buymeacoffee.com/sakshammittal";
  await context.route(profile, route => route.fulfill({ body: "Profile" }));
  await page.goto("/");
  const link = page.locator("footer").getByRole("link", { name: /buy me a coffee/i });
  await expect(link).toHaveAttribute("href", profile);
  const popup = page.waitForEvent("popup");
  await link.click();
  await expect(await popup).toHaveURL(profile);
});
