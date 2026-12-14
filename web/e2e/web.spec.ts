// The page in a real browser, on the seed data (src/server/testLedger.ts). The checks run in order on one signed-in
// page and share the database, so each builds on the one before.

import { type Browser, expect, type Page, test } from '@playwright/test'
import { addTestPasskey } from './passkey.ts'

test.describe.configure({ mode: 'serial' })

let page: Page
const main = () => page.getByRole('main')
const panel = () => page.getByRole('complementary', { name: 'Issue' })
const row = (title: string) => main().getByRole('link', { name: new RegExp(title) })
const saved = () => expect(page.getByRole('status')).toHaveCount(0)

async function freshPage(browser: Browser): Promise<Page> {
  const context = await browser.newContext()
  return context.newPage()
}

test('signed out, nothing is shown and a device without the passkey is told so', async ({ browser }) => {
  const p = await freshPage(browser)
  await p.goto('/')
  await expect(p.getByRole('button', { name: 'Sign in with a passkey' })).toBeVisible()
  await expect(p.getByText('Water the ferns')).toHaveCount(0)
  expect((await p.request.get('/api/board')).status()).toBe(401)
  await addTestPasskey(p, false)
  await p.getByRole('button', { name: 'Sign in with a passkey' }).click()
  await expect(p.getByRole('alert')).toContainText("Couldn't sign in")
  await expect(p.getByText('Water the ferns')).toHaveCount(0)
  await p.context().close()
})

test('the enrolled passkey signs in and lands on the current cycle', async ({ browser }) => {
  page = await freshPage(browser)
  await page.goto('/')
  await addTestPasskey(page)
  await page.getByRole('button', { name: 'Sign in with a passkey' }).click()
  await expect(page.getByRole('heading', { name: 'Current Cycle' })).toBeVisible()
  await expect(main().getByText(/^Cycle \d+ · \w{3} \d+ – \w{3} \d+$/)).toBeVisible()
  await expect(main().getByText(/^\d+ of \d+ done$/)).toBeVisible()
  await expect(main().getByRole('progressbar')).toBeVisible()
  const today = main().getByRole('region', { name: 'Today' })
  await expect(today.getByText('Water the ferns')).toBeVisible()
  await expect(today.getByText('Renew the library card')).toBeVisible()
  // Done, Canceled and Duplicate start folded.
  await expect(main().getByText('Return the borrowed ladder')).toHaveCount(0)
  await expect(row('Plan the spring beds')).toContainText('2 sub-issues')
})

test('an issue opens at its own URL, and edits to it are saved', async () => {
  await row('Plan the spring beds').click()
  await expect(page).toHaveURL(/\/issue\/MOR-3$/)
  await expect(panel().getByLabel('Title')).toHaveValue('Plan the spring beds')
  const subs = panel().getByRole('region', { name: 'Sub-issues' })
  await expect(subs.getByText('Buy seed packets')).toBeVisible()
  await expect(subs.getByText('Sketch the bed layout')).toBeVisible()

  await subs.getByPlaceholder('Add sub-issue').fill('Mark the bed corners')
  await subs.getByPlaceholder('Add sub-issue').press('Enter')
  await expect(subs.getByText('Mark the bed corners')).toBeVisible()

  await panel().getByLabel('Priority').selectOption({ label: 'Urgent' })
  await panel().getByRole('group', { name: 'Labels' }).getByRole('button', { name: 'Home' }).click()
  await panel()
    .getByRole('button', { name: /Tomatoes by the fence/ })
    .click()
  await panel().getByLabel('Description').fill('Tomatoes by the **fence**, herbs by the door. Parsley too.')
  await panel().getByLabel('Title').click()
  await saved()

  await page.reload()
  await expect(panel().getByLabel('Title')).toHaveValue('Plan the spring beds')
  await expect(panel().getByLabel('Priority')).toHaveValue('1')
  await expect(panel().getByRole('group', { name: 'Labels' }).getByRole('button', { name: 'Home' })).toHaveAttribute('aria-pressed', 'true')
  await expect(panel().getByRole('button', { name: /Parsley too/ })).toBeVisible()
  await expect(panel().locator('.markdown strong')).toHaveText('fence')
  await expect(panel().getByRole('region', { name: 'Sub-issues' }).getByText('Mark the bed corners')).toBeVisible()
  await expect(row('Plan the spring beds')).toContainText('3 sub-issues')

  await page.keyboard.press('Escape')
  await expect(panel()).toHaveCount(0)
  await expect(page).toHaveURL(/\/$/)
})

test('a new issue from the Garden project view lands in Garden', async () => {
  await page.getByRole('navigation', { name: 'Projects' }).getByRole('link', { name: 'Garden' }).click()
  await expect(page.getByRole('heading', { name: 'Garden' })).toBeVisible()
  await main().getByRole('button', { name: 'New issue' }).click()
  const dialog = page.getByRole('dialog', { name: 'New issue' })
  await expect(dialog.getByLabel('Project')).toHaveValue('Garden')
  await dialog.getByLabel('Issue title').fill('Order a bag of mulch')
  await dialog.getByRole('button', { name: 'Create issue' }).click()
  await expect(dialog).toHaveCount(0)
  await expect(row('Order a bag of mulch')).toBeVisible()
  await saved()
  await page.reload()
  await expect(row('Order a bag of mulch')).toBeVisible()
  await expect(row('Order a bag of mulch')).toContainText('Garden')
})

test('Mark Complete moves an issue into Done', async () => {
  await page.getByRole('navigation', { name: 'Views' }).getByRole('link', { name: 'Current Cycle' }).click()
  await row('Renew the library card').click()
  await panel().getByRole('button', { name: 'Mark Complete' }).click()
  await expect(panel().getByRole('button', { name: 'Reopen' })).toBeVisible()
  await saved()
  await expect(main().getByRole('region', { name: 'Today' }).getByText('Renew the library card')).toHaveCount(0)
  const done = main().getByRole('region', { name: 'Done' })
  await done.getByRole('button', { name: /^Done \d+$/ }).click()
  await expect(done.getByText('Renew the library card')).toBeVisible()
})

test('search finds an issue by a word in its title', async () => {
  await page.keyboard.press('Escape')
  await page.keyboard.press('/')
  await expect(page.getByLabel('Search issues')).toBeFocused()
  await page.keyboard.type('bike')
  await page.keyboard.press('Enter')
  await expect(page).toHaveURL(/\/search\?q=bike$/)
  await expect(page.getByRole('heading', { name: '“bike”' })).toBeVisible()
  await expect(row('Fix the bike chain')).toBeVisible()
  await expect(main().getByText('Water the ferns')).toHaveCount(0)
})

test('neither an issue nor anything under it is offered as its parent', async () => {
  await page.getByRole('navigation', { name: 'Views' }).getByRole('link', { name: 'All Issues' }).click()
  await row('Buy seed packets').click()
  const subs = panel().getByRole('region', { name: 'Sub-issues' })
  await subs.getByPlaceholder('Add sub-issue').fill('Compare seed prices')
  await subs.getByPlaceholder('Add sub-issue').press('Enter')
  await expect(subs.getByText('Compare seed prices')).toBeVisible()
  await saved()

  await row('Plan the spring beds').click()
  await expect(panel().getByLabel('Title')).toHaveValue('Plan the spring beds')
  const offered = await panel().getByLabel('Parent').locator('option').allTextContents()
  expect(offered.some((o) => o.includes('Fix the bike chain'))).toBe(true)
  for (const below of ['Plan the spring beds', 'Buy seed packets', 'Compare seed prices', 'Mark the bed corners'])
    expect(offered.some((o) => o.includes(below))).toBe(false)
})

test('typing a due date saves it once, when it is whole', async () => {
  await row('Fix the bike chain').click()
  await expect(panel().getByLabel('Title')).toHaveValue('Fix the bike chain')
  const writes: string[] = []
  const count = (r: import('@playwright/test').Request) => {
    if (r.method() === 'PATCH' && r.url().includes('/api/issues/')) writes.push(r.postData() ?? '')
  }
  page.on('request', count)
  const due = panel().getByLabel('Due date')
  await due.focus()
  await page.keyboard.type('03042031')
  await due.press('Enter')
  await saved()
  await due.blur()
  await saved()
  page.off('request', count)
  expect(writes).toEqual([JSON.stringify({ due: '2031-03-04' })])

  await page.reload()
  await expect(panel().getByLabel('Due date')).toHaveValue('2031-03-04')
  await panel().getByRole('button', { name: 'Clear' }).click()
  await saved()
  await page.reload()
  await expect(panel().getByLabel('Due date')).toHaveValue('')
})

test('signing out goes back to sign-in and the board is closed', async () => {
  await page.getByRole('button', { name: 'Sign out' }).click()
  await expect(page.getByRole('button', { name: 'Sign in with a passkey' })).toBeVisible()
  await expect(page.getByText('Fix the bike chain')).toHaveCount(0)
  expect((await page.request.get('/api/board')).status()).toBe(401)
  await page.context().close()
})
