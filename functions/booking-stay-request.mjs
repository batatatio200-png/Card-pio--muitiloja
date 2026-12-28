import { makeBookingHandler } from './_booking-gateway.mjs';
const handler = makeBookingHandler('booking_public_request_stay');
export const onRequestPost = (context) => handler(context.request, context);
