(() => {
  const value = 'Stroom 学习 🙂';
  const bytes = Buffer.from(value, 'utf8');
  let decoded;
  decoded = bytes.toString('utf8');

  if (decoded !== value) {
    console.log('RESULT:FAIL');
    throw new Error('UTF-8 round-trip mismatch');
  }

  console.log('IOS_RAW_UTF8_ROUNDTRIP:' + Buffer.from(decoded, 'utf8').toString('hex'));
  console.log('RESULT:PASS');
})()
