import unittest

from fortschritt import CROWD_MIN_OK, short, state
from stimmen import MAX_JE_NETZ, bewerte

H = 'abc123'


def vote(v, device='x', current=True, answered=True, netz=None):
    return {'qid': '2024_AC108', 'vote': v, 'hash': H if current else 'alt',
            'answered': answered, 'device': device,
            'device_ip_hash': netz or f'netz-{device}'}


def oks(n, **kw):
    return [vote('ok', device=f'g{i}', **kw) for i in range(n)]


class BewerteTest(unittest.TestCase):
    def test_ein_geraet_zaehlt_einmal(self):
        self.assertEqual(bewerte([vote('ok')] * 5, H)[0], 1)

    def test_hoechstens_zwei_geraete_je_netz(self):
        votes = [vote('ok', device=f'g{i}', netz='schule') for i in range(6)]
        self.assertEqual(bewerte(votes, H)[0], MAX_JE_NETZ)

    def test_nur_aktuelle_fassung_und_nach_richtiger_antwort(self):
        self.assertEqual(bewerte(oks(3, current=False), H)[0], 0)
        self.assertEqual(bewerte(oks(3, answered=False), H)[0], 0)

    def test_einwand_abgelehnt(self):
        votes = oks(3) + [vote('falsch', device='k')]
        self.assertEqual(len(bewerte(votes, H)[1]), 1)
        self.assertEqual(bewerte(votes, H, {('2024_AC108', H, 'k')})[1], [])
        # Ablehnung gilt nur für die Fassung, zu der sie gehört
        self.assertEqual(len(bewerte(votes, H, {('2024_AC108', 'alt', 'k')})[1]), 1)


class StateTest(unittest.TestCase):
    e = {'status': 'entwurf', 'rechnung_geprueft': True, 'hash': H}

    def test_ohne_und_entwurf(self):
        self.assertEqual(state(None, []), 'ohne')
        self.assertEqual(state({'status': 'entwurf', 'hash': H}, []), 'entwurf')
        self.assertEqual(state(self.e, []), 'nachgerechnet')

    def test_meldung_geht_vor(self):
        votes = oks(CROWD_MIN_OK) + [vote('falsch', device='k')]
        self.assertEqual(state(self.e, votes), 'gemeldet')

    def test_crowd(self):
        self.assertEqual(state(self.e, oks(CROWD_MIN_OK)), 'crowd')
        self.assertEqual(state(self.e, oks(CROWD_MIN_OK - 1)), 'nachgerechnet')
        # Meldung zu einer alten Fassung zählt nicht mehr
        self.assertEqual(state(self.e, [vote('falsch', current=False)]), 'nachgerechnet')

    def test_geprueft_schlaegt_alles(self):
        self.assertEqual(state({'status': 'geprueft', 'hash': H}, [vote('falsch')]),
                         'geprueft')

    def test_kurzform(self):
        self.assertEqual(short('2024_AC108'), 'AC108')


if __name__ == '__main__':
    unittest.main()
