# PherkCoffee Barista

Record purchases, award loyalty points, and redeem rewards at your café's counter.

**[Open PherkCoffee Barista](https://pherkcoffee-barista.vercel.app)**

Open the link in your phone's browser and sign in with the staff account your café manager created for you. If you have access to more than one café, check that the right café is selected before serving a customer.

## Award points for a purchase

1. In **Counter**, tap **Scan membership QR** and scan the customer's member code. You can also enter their member ID or paste the code.
2. Verify the customer's name. Enter the purchase amount in USD and the receipt reference.
3. Review the details, then tap **Award points**. The app shows the points awarded and the updated balance. If you retry the same purchase, keep the original receipt reference to avoid recording it twice.

## Redeem a reward

1. In **Redeem**, scan the customer's reward QR or paste their reward code, then review the preview.
2. Verify the reward and the points cost. Hand the customer their reward and tap **Confirm redemption**.
3. Check the confirmation before moving on. If the code has expired, ask the customer to open a fresh code in their app.

Allow camera access when your browser asks. If the camera is unavailable, use the manual fields in **Counter** or **Redeem**. Use **Account** to sign out at the end of your shift. If your café is missing, ask your manager to check your staff access and the café's subscription status.

## Developer notes

The Flutter app uses the shared API maintained in the Customer repository. [Shared API](https://github.com/Group08-PherkCoffee/PherkCoffee-Customer) · [Purchase workflow](docs/purchase-recording.md) · [Local review guide](docs/sprint2-implementation.md)
