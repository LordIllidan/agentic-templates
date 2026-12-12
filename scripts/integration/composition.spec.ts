// Template integration test: shell (port 4200) composes the default remote "example" (port 4201).
// Copied into the rendered shell's e2e folder by scripts/test-template.sh --integration.
import { expect, test } from '@playwright/test';

test('shell loads the remote routes inside its layout', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (error) => errors.push(error.message));

  await page.goto('/?remotes=reset');
  await page.getByTestId('nav-example').click();

  await expect(page).toHaveURL(/\/example$/);
  await expect(page.getByTestId('example-table')).toContainText('Pierwszy element');
  // Rendered inside the shell layout, not the remote's standalone harness.
  await expect(page.getByTestId('standalone-badge')).toHaveCount(0);
  await expect(page.getByTestId('remote-unavailable')).toHaveCount(0);

  // Remote UI is interactive when composed (shared Angular instance works).
  await page.getByTestId('new-item-name').fill('Z integracji');
  await page.getByTestId('add-item').click();
  await expect(page.getByTestId('example-table')).toContainText('Z integracji');

  expect(errors).toEqual([]);
});
